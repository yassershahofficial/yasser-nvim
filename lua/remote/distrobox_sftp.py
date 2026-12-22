#!/usr/bin/env python3
"""
SFTP v3 bridge for mounting Distrobox containers via sshfs.

Invoked by sshfs via `-o ssh_command=...`. Uses environment variables:
  YCONNECT_DBX_RUNTIME    Container engine binary (podman, docker, lilipod)
  YCONNECT_DBX_CONTAINER  Container name
  YCONNECT_DBX_MOUNT_DIR  Host FUSE mountpoint (blocked to prevent self-deadlock)

Strategy:
  1. If python3 exists in the container, exec this script with `--serve` inside
     the container as the host UID:GID (works for both Podman and Docker).
  2. Otherwise, if /proc/<pid>/root is accessible on the host (rootless Podman),
     serve directly from the host with root-confined symlink resolution.
  3. Otherwise, fall back to a native sftp-server binary inside the container.
"""

import errno
import os
import posixpath
import stat
import struct
import subprocess
import sys

# SFTP v3 packet types
SSH_FXP_INIT = 1
SSH_FXP_VERSION = 2
SSH_FXP_OPEN = 3
SSH_FXP_CLOSE = 4
SSH_FXP_READ = 5
SSH_FXP_WRITE = 6
SSH_FXP_LSTAT = 7
SSH_FXP_FSTAT = 8
SSH_FXP_SETSTAT = 9
SSH_FXP_FSETSTAT = 10
SSH_FXP_OPENDIR = 11
SSH_FXP_READDIR = 12
SSH_FXP_REMOVE = 13
SSH_FXP_MKDIR = 14
SSH_FXP_RMDIR = 15
SSH_FXP_REALPATH = 16
SSH_FXP_STAT = 17
SSH_FXP_RENAME = 18
SSH_FXP_READLINK = 19
SSH_FXP_SYMLINK = 20
SSH_FXP_STATUS = 101
SSH_FXP_HANDLE = 102
SSH_FXP_DATA = 103
SSH_FXP_NAME = 104
SSH_FXP_ATTRS = 105
SSH_FXP_EXTENDED = 200
SSH_FXP_EXTENDED_REPLY = 201

# SFTP v3 status codes
SSH_FX_OK = 0
SSH_FX_EOF = 1
SSH_FX_NO_SUCH_FILE = 2
SSH_FX_PERMISSION_DENIED = 3
SSH_FX_FAILURE = 4
SSH_FX_BAD_MESSAGE = 5
SSH_FX_OP_UNSUPPORTED = 8

# SFTP v3 open flags
SSH_FXF_READ = 0x00000001
SSH_FXF_WRITE = 0x00000002
SSH_FXF_APPEND = 0x00000004
SSH_FXF_CREAT = 0x00000008
SSH_FXF_TRUNC = 0x00000010
SSH_FXF_EXCL = 0x00000020

# SFTP v3 attribute flags
SSH_FILEXFER_ATTR_SIZE = 0x00000001
SSH_FILEXFER_ATTR_UIDGID = 0x00000002
SSH_FILEXFER_ATTR_PERMISSIONS = 0x00000004
SSH_FILEXFER_ATTR_ACMODTIME = 0x00000008
SSH_FILEXFER_ATTR_EXTENDED = 0x80000000

MAX_SYMLINKS = 40
READDIR_BATCH = 64
MAX_READ_LEN = 256 * 1024


def _clamp_u32(val):
    v = int(val)
    if v < 0:
        return 0
    if v > 0xFFFFFFFF:
        return 0xFFFFFFFF
    return v


def _pack_bytes(b):
    return struct.pack(">I", len(b)) + b


def _pack_str(s):
    return _pack_bytes(s.encode("utf-8", "surrogateescape"))


def _pack_attrs(st):
    flags = (
        SSH_FILEXFER_ATTR_SIZE
        | SSH_FILEXFER_ATTR_UIDGID
        | SSH_FILEXFER_ATTR_PERMISSIONS
        | SSH_FILEXFER_ATTR_ACMODTIME
    )
    return struct.pack(
        ">IQIIIII",
        flags,
        max(0, st.st_size),
        _clamp_u32(st.st_uid),
        _clamp_u32(st.st_gid),
        _clamp_u32(st.st_mode),
        _clamp_u32(st.st_atime),
        _clamp_u32(st.st_mtime),
    )


def _errno_to_status(err):
    code = getattr(err, "errno", None)
    if code in (errno.ENOENT, errno.ENOTDIR):
        return SSH_FX_NO_SUCH_FILE
    if code in (errno.EACCES, errno.EPERM, errno.EROFS):
        return SSH_FX_PERMISSION_DENIED
    if code in (errno.EOPNOTSUPP, errno.ENOSYS):
        return SSH_FX_OP_UNSUPPORTED
    return SSH_FX_FAILURE


class Reader:
    def __init__(self, data):
        self.data = data
        self.pos = 0

    def u32(self):
        val = struct.unpack_from(">I", self.data, self.pos)[0]
        self.pos += 4
        return val

    def u64(self):
        val = struct.unpack_from(">Q", self.data, self.pos)[0]
        self.pos += 8
        return val

    def raw_bytes(self):
        length = self.u32()
        end = self.pos + length
        out = self.data[self.pos : end]
        self.pos = end
        return out

    def text(self):
        return self.raw_bytes().decode("utf-8", "surrogateescape")

    def attrs(self):
        flags = self.u32()
        out = {}
        if flags & SSH_FILEXFER_ATTR_SIZE:
            out["size"] = self.u64()
        if flags & SSH_FILEXFER_ATTR_UIDGID:
            out["uid"] = self.u32()
            out["gid"] = self.u32()
        if flags & SSH_FILEXFER_ATTR_PERMISSIONS:
            out["permissions"] = self.u32()
        if flags & SSH_FILEXFER_ATTR_ACMODTIME:
            out["atime"] = self.u32()
            out["mtime"] = self.u32()
        if flags & SSH_FILEXFER_ATTR_EXTENDED:
            count = self.u32()
            for _ in range(count):
                self.raw_bytes()
                self.raw_bytes()
        return out


class SFTPServer:
    def __init__(self, root_dir="/", mount_dir=""):
        self.root_dir = root_dir.rstrip("/") or "/"
        self.confined = self.root_dir != "/"
        self.blocked_prefixes = []
        if mount_dir:
            norm_m = posixpath.normpath(mount_dir)
            if norm_m != "/":
                self.blocked_prefixes.append(norm_m)
                self.blocked_prefixes.append(posixpath.normpath("/run/host" + norm_m))
        self.next_handle = 1
        self.file_handles = {}  # handle_bytes -> (fd, is_append)
        self.dir_handles = {}  # handle_bytes -> [container_dir, host_dir, entries, idx]
        self.in_fd = sys.stdin.fileno()
        self.out_fd = sys.stdout.fileno()

    def _read_exact(self, n):
        chunks = []
        remaining = n
        while remaining > 0:
            chunk = os.read(self.in_fd, remaining)
            if not chunk:
                return None
            chunks.append(chunk)
            remaining -= len(chunk)
        return b"".join(chunks)

    def _write_all(self, data):
        view = memoryview(data)
        total = len(data)
        written = 0
        while written < total:
            n = os.write(self.out_fd, view[written:])
            if n <= 0:
                raise BrokenPipeError("stdout closed")
            written += n

    def _send(self, pkt_type, payload):
        body = bytes([pkt_type]) + payload
        self._write_all(struct.pack(">I", len(body)) + body)

    def _send_status(self, req_id, code, msg=""):
        payload = struct.pack(">II", req_id, code) + _pack_str(msg) + _pack_str("")
        self._send(SSH_FXP_STATUS, payload)

    def _is_blocked(self, container_path):
        for prefix in self.blocked_prefixes:
            if container_path == prefix or container_path.startswith(prefix + "/"):
                return True
        return False

    def _host_path(self, container_path):
        if not self.confined:
            return container_path
        if container_path == "/":
            return self.root_dir
        return self.root_dir + container_path

    def _resolve(self, raw_path, follow_last=True, allow_missing=False):
        if not raw_path or raw_path == ".":
            raw_path = "/"
        elif not raw_path.startswith("/"):
            raw_path = "/" + raw_path

        if not self.confined:
            norm = posixpath.normpath(raw_path)
            if norm.startswith("//"):
                norm = "/" + norm.lstrip("/")
            if self._is_blocked(norm):
                raise PermissionError(errno.EACCES, "Blocked mount path", norm)
            # Also check resolved realpath when following symlinks to avoid symlink loop into mount_dir.
            if self.blocked_prefixes and follow_last:
                real = os.path.realpath(norm)
                if self._is_blocked(real):
                    raise PermissionError(errno.EACCES, "Blocked mount path", norm)
            return norm, norm

        parts = [p for p in raw_path.split("/") if p]
        resolved = []
        pending = parts
        symlinks = 0

        while pending:
            comp = pending.pop(0)
            if comp == "" or comp == ".":
                continue
            if comp == "..":
                if resolved:
                    resolved.pop()
                continue

            candidate = "/" + "/".join(resolved + [comp])
            if self._is_blocked(candidate):
                raise PermissionError(errno.EACCES, "Blocked mount path", candidate)

            is_last = len(pending) == 0
            if is_last and not follow_last:
                resolved.append(comp)
                break

            host_candidate = self._host_path(candidate)
            try:
                st = os.lstat(host_candidate)
            except FileNotFoundError:
                if allow_missing:
                    resolved.append(comp)
                    continue
                raise

            if stat.S_ISLNK(st.st_mode):
                symlinks += 1
                if symlinks > MAX_SYMLINKS:
                    raise OSError(errno.ELOOP, "Too many levels of symbolic links", candidate)
                target = os.readlink(host_candidate)
                target_parts = [p for p in target.split("/") if p]
                if target.startswith("/"):
                    resolved = []
                pending = target_parts + pending
            else:
                resolved.append(comp)

        final_container = "/" + "/".join(resolved) if resolved else "/"
        if self._is_blocked(final_container):
            raise PermissionError(errno.EACCES, "Blocked mount path", final_container)
        return final_container, self._host_path(final_container)

    def _alloc_handle(self):
        h = struct.pack(">I", self.next_handle)
        self.next_handle += 1
        return h

    def _apply_attrs(self, target, attrs, is_fd=False):
        if "size" in attrs:
            if is_fd:
                os.ftruncate(target, attrs["size"])
            else:
                os.truncate(target, attrs["size"])
        if "uid" in attrs and "gid" in attrs:
            try:
                if is_fd:
                    os.fchown(target, attrs["uid"], attrs["gid"])
                else:
                    os.chown(target, attrs["uid"], attrs["gid"])
            except PermissionError:
                # Ignore no-op chown failures under user namespaces when uid/gid already matches.
                st = os.fstat(target) if is_fd else os.stat(target)
                if st.st_uid != attrs["uid"] or st.st_gid != attrs["gid"]:
                    raise
        if "permissions" in attrs:
            mode = attrs["permissions"] & 0o7777
            if is_fd:
                os.fchmod(target, mode)
            else:
                os.chmod(target, mode)
        if "atime" in attrs and "mtime" in attrs:
            os.utime(target, (attrs["atime"], attrs["mtime"]))

    def _handle_open(self, req_id, r):
        path = r.text()
        pflags = r.u32()
        attrs = r.attrs()

        if (pflags & SSH_FXF_READ) and (pflags & SSH_FXF_WRITE):
            flags = os.O_RDWR
        elif pflags & SSH_FXF_WRITE:
            flags = os.O_WRONLY
        else:
            flags = os.O_RDONLY

        is_append = bool(pflags & SSH_FXF_APPEND)
        if is_append:
            flags |= os.O_APPEND
        if pflags & SSH_FXF_CREAT:
            flags |= os.O_CREAT
        if pflags & SSH_FXF_TRUNC:
            flags |= os.O_TRUNC
        if pflags & SSH_FXF_EXCL:
            flags |= os.O_EXCL

        mode = (attrs["permissions"] & 0o7777) if "permissions" in attrs else 0o666
        follow_last = not bool((pflags & SSH_FXF_CREAT) and (pflags & SSH_FXF_EXCL))
        allow_missing = bool(pflags & SSH_FXF_CREAT)
        _, host_path = self._resolve(path, follow_last=follow_last, allow_missing=allow_missing)
        fd = os.open(host_path, flags, mode)
        h = self._alloc_handle()
        self.file_handles[h] = (fd, is_append)
        self._send(SSH_FXP_HANDLE, struct.pack(">I", req_id) + _pack_bytes(h))

    def _handle_close(self, req_id, r):
        h = r.raw_bytes()
        if h in self.file_handles:
            fd, _ = self.file_handles.pop(h)
            os.close(fd)
            self._send_status(req_id, SSH_FX_OK)
        elif h in self.dir_handles:
            self.dir_handles.pop(h)
            self._send_status(req_id, SSH_FX_OK)
        else:
            self._send_status(req_id, SSH_FX_FAILURE, "Invalid handle")

    def _handle_read(self, req_id, r):
        h = r.raw_bytes()
        offset = r.u64()
        length = min(r.u32(), MAX_READ_LEN)
        entry = self.file_handles.get(h)
        if not entry:
            self._send_status(req_id, SSH_FX_FAILURE, "Invalid handle")
            return
        fd, _ = entry
        data = os.pread(fd, length, offset)
        if not data:
            self._send_status(req_id, SSH_FX_EOF)
        else:
            self._send(SSH_FXP_DATA, struct.pack(">I", req_id) + _pack_bytes(data))

    def _handle_write(self, req_id, r):
        h = r.raw_bytes()
        offset = r.u64()
        data = r.raw_bytes()
        entry = self.file_handles.get(h)
        if not entry:
            self._send_status(req_id, SSH_FX_FAILURE, "Invalid handle")
            return
        fd, is_append = entry
        view = memoryview(data)
        total = len(data)
        written = 0
        while written < total:
            if is_append:
                n = os.write(fd, view[written:])
            else:
                n = os.pwrite(fd, view[written:], offset + written)
            if n <= 0:
                raise OSError(errno.EIO, "Short write")
            written += n
        self._send_status(req_id, SSH_FX_OK)

    def _handle_stat(self, req_id, r, follow_last):
        path = r.text()
        c_path, host_path = self._resolve(path, follow_last=follow_last)
        use_stat = follow_last or (self.confined and c_path == "/")
        st = os.stat(host_path) if use_stat else os.lstat(host_path)
        self._send(SSH_FXP_ATTRS, struct.pack(">I", req_id) + _pack_attrs(st))

    def _handle_fstat(self, req_id, r):
        h = r.raw_bytes()
        entry = self.file_handles.get(h)
        if not entry:
            self._send_status(req_id, SSH_FX_FAILURE, "Invalid handle")
            return
        fd, _ = entry
        st = os.fstat(fd)
        self._send(SSH_FXP_ATTRS, struct.pack(">I", req_id) + _pack_attrs(st))

    def _handle_setstat(self, req_id, r):
        path = r.text()
        attrs = r.attrs()
        _, host_path = self._resolve(path, follow_last=True)
        self._apply_attrs(host_path, attrs, is_fd=False)
        self._send_status(req_id, SSH_FX_OK)

    def _handle_fsetstat(self, req_id, r):
        h = r.raw_bytes()
        attrs = r.attrs()
        entry = self.file_handles.get(h)
        if not entry:
            self._send_status(req_id, SSH_FX_FAILURE, "Invalid handle")
            return
        fd, _ = entry
        self._apply_attrs(fd, attrs, is_fd=True)
        self._send_status(req_id, SSH_FX_OK)

    def _handle_opendir(self, req_id, r):
        path = r.text()
        c_path, host_path = self._resolve(path, follow_last=True)
        names = [".", ".."] + os.listdir(host_path)
        h = self._alloc_handle()
        self.dir_handles[h] = [c_path, host_path, names, 0]
        self._send(SSH_FXP_HANDLE, struct.pack(">I", req_id) + _pack_bytes(h))

    def _handle_readdir(self, req_id, r):
        h = r.raw_bytes()
        state = self.dir_handles.get(h)
        if not state:
            self._send_status(req_id, SSH_FX_FAILURE, "Invalid handle")
            return
        c_dir, host_dir, names, idx = state
        if idx >= len(names):
            self._send_status(req_id, SSH_FX_EOF)
            return

        parts = []
        count = 0
        total = len(names)
        while idx < total and count < READDIR_BATCH:
            name = names[idx]
            idx += 1
            if name not in (".", ".."):
                child_c = ("/" + name) if c_dir == "/" else (c_dir + "/" + name)
                if self._is_blocked(child_c):
                    continue
                child_host = os.path.join(host_dir, name)
            elif name == ".":
                child_host = host_dir
            else:
                parent_c = posixpath.dirname(c_dir)
                child_host = self._host_path(parent_c)

            try:
                if self.confined and child_host == self.root_dir:
                    st = os.stat(child_host)
                else:
                    st = os.lstat(child_host)
            except OSError:
                continue

            parts.append(_pack_str(name) + _pack_str(name) + _pack_attrs(st))
            count += 1

        state[3] = idx
        if count == 0:
            self._send_status(req_id, SSH_FX_EOF)
        else:
            self._send(SSH_FXP_NAME, struct.pack(">II", req_id, count) + b"".join(parts))

    def _handle_remove(self, req_id, r):
        path = r.text()
        _, host_path = self._resolve(path, follow_last=False)
        os.unlink(host_path)
        self._send_status(req_id, SSH_FX_OK)

    def _handle_mkdir(self, req_id, r):
        path = r.text()
        attrs = r.attrs()
        mode = (attrs["permissions"] & 0o7777) if "permissions" in attrs else 0o777
        _, host_path = self._resolve(path, follow_last=False, allow_missing=True)
        os.mkdir(host_path, mode)
        self._send_status(req_id, SSH_FX_OK)

    def _handle_rmdir(self, req_id, r):
        path = r.text()
        _, host_path = self._resolve(path, follow_last=False)
        os.rmdir(host_path)
        self._send_status(req_id, SSH_FX_OK)

    def _handle_realpath(self, req_id, r):
        path = r.text()
        c_path, _ = self._resolve(path, follow_last=True, allow_missing=True)
        entry = _pack_str(c_path) + _pack_str(c_path) + struct.pack(">I", 0)
        self._send(SSH_FXP_NAME, struct.pack(">II", req_id, 1) + entry)

    def _handle_rename(self, req_id, r, posix=False):
        old_path = r.text()
        new_path = r.text()
        _, host_old = self._resolve(old_path, follow_last=False)
        _, host_new = self._resolve(new_path, follow_last=False, allow_missing=True)
        if posix:
            os.replace(host_old, host_new)
        else:
            if os.path.lexists(host_new):
                self._send_status(req_id, SSH_FX_FAILURE, "Destination exists")
                return
            os.rename(host_old, host_new)
        self._send_status(req_id, SSH_FX_OK)

    def _handle_readlink(self, req_id, r):
        path = r.text()
        _, host_path = self._resolve(path, follow_last=False)
        target = os.readlink(host_path)
        entry = _pack_str(target) + _pack_str(target) + struct.pack(">I", 0)
        self._send(SSH_FXP_NAME, struct.pack(">II", req_id, 1) + entry)

    def _handle_symlink(self, req_id, r):
        # OpenSSH and sshfs send (targetpath, linkpath) order.
        target_path = r.text()
        link_path = r.text()
        _, host_link = self._resolve(link_path, follow_last=False, allow_missing=True)
        os.symlink(target_path, host_link)
        self._send_status(req_id, SSH_FX_OK)

    def _handle_extended(self, req_id, r):
        ext = r.text()
        if ext == "posix-rename@openssh.com":
            self._handle_rename(req_id, r, posix=True)
        elif ext == "hardlink@openssh.com":
            old_path = r.text()
            new_path = r.text()
            _, host_old = self._resolve(old_path, follow_last=False)
            _, host_new = self._resolve(new_path, follow_last=False, allow_missing=True)
            os.link(host_old, host_new)
            self._send_status(req_id, SSH_FX_OK)
        elif ext == "statvfs@openssh.com":
            path = r.text()
            _, host_path = self._resolve(path, follow_last=True)
            vfs = os.statvfs(host_path)
            payload = struct.pack(
                ">IQQQQQQQQQQQ",
                req_id,
                vfs.f_bsize,
                vfs.f_frsize,
                vfs.f_blocks,
                vfs.f_bfree,
                vfs.f_bavail,
                vfs.f_files,
                vfs.f_ffree,
                vfs.f_favail,
                getattr(vfs, "f_fsid", 0),
                vfs.f_flag,
                vfs.f_namemax,
            )
            self._send(SSH_FXP_EXTENDED_REPLY, payload)
        else:
            self._send_status(req_id, SSH_FX_OP_UNSUPPORTED, f"Unsupported extension: {ext}")

    def serve(self):
        try:
            while True:
                hdr = self._read_exact(4)
                if not hdr:
                    break
                pkt_len = struct.unpack(">I", hdr)[0]
                if pkt_len < 1 or pkt_len > 32 * 1024 * 1024:
                    break
                pkt = self._read_exact(pkt_len)
                if not pkt:
                    break
                pkt_type = pkt[0]
                r = Reader(pkt[1:])

                if pkt_type == SSH_FXP_INIT:
                    payload = (
                        struct.pack(">I", 3)
                        + _pack_str("posix-rename@openssh.com")
                        + _pack_str("1")
                        + _pack_str("statvfs@openssh.com")
                        + _pack_str("2")
                        + _pack_str("hardlink@openssh.com")
                        + _pack_str("1")
                    )
                    self._send(SSH_FXP_VERSION, payload)
                    continue

                req_id = r.u32()
                try:
                    if pkt_type == SSH_FXP_OPEN:
                        self._handle_open(req_id, r)
                    elif pkt_type == SSH_FXP_CLOSE:
                        self._handle_close(req_id, r)
                    elif pkt_type == SSH_FXP_READ:
                        self._handle_read(req_id, r)
                    elif pkt_type == SSH_FXP_WRITE:
                        self._handle_write(req_id, r)
                    elif pkt_type == SSH_FXP_LSTAT:
                        self._handle_stat(req_id, r, follow_last=False)
                    elif pkt_type == SSH_FXP_STAT:
                        self._handle_stat(req_id, r, follow_last=True)
                    elif pkt_type == SSH_FXP_FSTAT:
                        self._handle_fstat(req_id, r)
                    elif pkt_type == SSH_FXP_SETSTAT:
                        self._handle_setstat(req_id, r)
                    elif pkt_type == SSH_FXP_FSETSTAT:
                        self._handle_fsetstat(req_id, r)
                    elif pkt_type == SSH_FXP_OPENDIR:
                        self._handle_opendir(req_id, r)
                    elif pkt_type == SSH_FXP_READDIR:
                        self._handle_readdir(req_id, r)
                    elif pkt_type == SSH_FXP_REMOVE:
                        self._handle_remove(req_id, r)
                    elif pkt_type == SSH_FXP_MKDIR:
                        self._handle_mkdir(req_id, r)
                    elif pkt_type == SSH_FXP_RMDIR:
                        self._handle_rmdir(req_id, r)
                    elif pkt_type == SSH_FXP_REALPATH:
                        self._handle_realpath(req_id, r)
                    elif pkt_type == SSH_FXP_RENAME:
                        self._handle_rename(req_id, r, posix=False)
                    elif pkt_type == SSH_FXP_READLINK:
                        self._handle_readlink(req_id, r)
                    elif pkt_type == SSH_FXP_SYMLINK:
                        self._handle_symlink(req_id, r)
                    elif pkt_type == SSH_FXP_EXTENDED:
                        self._handle_extended(req_id, r)
                    else:
                        self._send_status(req_id, SSH_FX_OP_UNSUPPORTED, f"Unsupported op: {pkt_type}")
                except OSError as exc:
                    self._send_status(req_id, _errno_to_status(exc), str(exc))
                except Exception as exc:
                    self._send_status(req_id, SSH_FX_FAILURE, str(exc))
        finally:
            for fd, _ in list(self.file_handles.values()):
                try:
                    os.close(fd)
                except OSError:
                    pass
            self.file_handles.clear()
            self.dir_handles.clear()


def _launch_bridge():
    runtime = os.environ.get("YCONNECT_DBX_RUNTIME", "")
    container = os.environ.get("YCONNECT_DBX_CONTAINER", "")
    mount_dir = os.environ.get("YCONNECT_DBX_MOUNT_DIR", "")
    if not runtime or not container:
        sys.stderr.write("Missing YCONNECT_DBX_RUNTIME or YCONNECT_DBX_CONTAINER\n")
        sys.exit(1)

    user_spec = f"{os.getuid()}:{os.getgid()}"

    # 1. Prefer running this SFTP server inside the container via python3
    #    (native mount namespace, works for both Podman and Docker).
    py_check = subprocess.run(
        [runtime, "exec", "--user", user_spec, container, "sh", "-c", "command -v python3"],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    if py_check.returncode == 0 and py_check.stdout.strip():
        py_bin = py_check.stdout.strip().splitlines()[0]
        with open(os.path.abspath(__file__), "r", encoding="utf-8") as fh:
            source = fh.read()
        os.execvp(
            runtime,
            [
                runtime,
                "exec",
                "-i",
                "--user",
                user_spec,
                container,
                py_bin,
                "-u",
                "-c",
                source,
                "--serve",
                "--root",
                "/",
                "--mount-dir",
                mount_dir,
            ],
        )

    # 2. For rootless Podman containers without python3, serve /proc/<pid>/root
    #    directly from the host with root-confined symlink resolution.
    pid_res = subprocess.run(
        [runtime, "inspect", "--type", "container", "--format", "{{.State.Pid}}", container],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    if pid_res.returncode == 0:
        pid_str = pid_res.stdout.strip()
        if pid_str.isdigit() and int(pid_str) > 0:
            proc_root = f"/proc/{pid_str}/root"
            try:
                os.listdir(proc_root)
                SFTPServer(root_dir=proc_root, mount_dir=mount_dir).serve()
                return
            except OSError:
                pass

    # 3. Last fallback: native sftp-server inside the container (e.g. Docker without python3).
    sftp_check = subprocess.run(
        [
            runtime,
            "exec",
            "--user",
            user_spec,
            container,
            "sh",
            "-c",
            "for p in /usr/lib/openssh/sftp-server /usr/libexec/openssh/sftp-server "
            "/usr/lib/ssh/sftp-server /usr/lib/sftp-server; do "
            '[ -x "$p" ] && printf "%s" "$p" && exit 0; done; exit 1',
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    if sftp_check.returncode == 0 and sftp_check.stdout.strip():
        sftp_bin = sftp_check.stdout.strip()
        os.execvp(runtime, [runtime, "exec", "-i", "--user", user_spec, container, sftp_bin])

    sys.stderr.write(
        f"Cannot mount distrobox '{container}': container has neither python3 nor sftp-server, "
        "and /proc/<pid>/root is not accessible on host.\n"
    )
    sys.exit(1)


def main():
    if "--serve" in sys.argv:
        root_dir = "/"
        mount_dir = ""
        args = sys.argv[1:]
        i = 0
        while i < len(args):
            if args[i] == "--root" and i + 1 < len(args):
                root_dir = args[i + 1]
                i += 2
            elif args[i] == "--mount-dir" and i + 1 < len(args):
                mount_dir = args[i + 1]
                i += 2
            else:
                i += 1
        SFTPServer(root_dir=root_dir, mount_dir=mount_dir).serve()
        return

    _launch_bridge()


if __name__ == "__main__":
    main()
