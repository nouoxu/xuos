#!/usr/bin/env python3
"""Host-side xHCI USB3 Debug Capability (DbC) serial console client for macOS/Linux.

Uses libusb-1.0 directly via Python ctypes (zero external pip dependencies).
Connects to XUOS DbC target (VID=0x1D6B, PID=0x0010), streams captured boot logs
and live console output to stdout + log file, and bridges interactive stdin lines.
"""

from __future__ import annotations

import argparse
import ctypes
import ctypes.util
import os
import select
import sys
import time
from pathlib import Path

DBC_VID = 0x1D6B
DBC_PID = 0x0010

LIBUSB_SUCCESS = 0
LIBUSB_ERROR_TIMEOUT = -7
LIBUSB_ERROR_NO_DEVICE = -4
LIBUSB_ENDPOINT_DIR_MASK = 0x80
LIBUSB_TRANSFER_TYPE_MASK = 0x03
LIBUSB_TRANSFER_TYPE_BULK = 0x02


class LibusbDeviceDescriptor(ctypes.Structure):
    _fields_ = [
        ("bLength", ctypes.c_uint8),
        ("bDescriptorType", ctypes.c_uint8),
        ("bcdUSB", ctypes.c_uint16),
        ("bDeviceClass", ctypes.c_uint8),
        ("bDeviceSubClass", ctypes.c_uint8),
        ("bDeviceProtocol", ctypes.c_uint8),
        ("bMaxPacketSize0", ctypes.c_uint8),
        ("idVendor", ctypes.c_uint16),
        ("idProduct", ctypes.c_uint16),
        ("bcdDevice", ctypes.c_uint16),
        ("iManufacturer", ctypes.c_uint8),
        ("iProduct", ctypes.c_uint8),
        ("iSerialNumber", ctypes.c_uint8),
        ("bNumConfigurations", ctypes.c_uint8),
    ]


class LibusbEndpointDescriptor(ctypes.Structure):
    _fields_ = [
        ("bLength", ctypes.c_uint8),
        ("bDescriptorType", ctypes.c_uint8),
        ("bEndpointAddress", ctypes.c_uint8),
        ("bmAttributes", ctypes.c_uint8),
        ("wMaxPacketSize", ctypes.c_uint16),
        ("bInterval", ctypes.c_uint8),
        ("bRefresh", ctypes.c_uint8),
        ("bSynchAddress", ctypes.c_uint8),
        ("extra", ctypes.POINTER(ctypes.c_uint8)),
        ("extra_length", ctypes.c_int),
    ]


class LibusbInterfaceDescriptor(ctypes.Structure):
    _fields_ = [
        ("bLength", ctypes.c_uint8),
        ("bDescriptorType", ctypes.c_uint8),
        ("bInterfaceNumber", ctypes.c_uint8),
        ("bAlternateSetting", ctypes.c_uint8),
        ("bNumEndpoints", ctypes.c_uint8),
        ("bInterfaceClass", ctypes.c_uint8),
        ("bInterfaceSubClass", ctypes.c_uint8),
        ("bInterfaceProtocol", ctypes.c_uint8),
        ("iInterface", ctypes.c_uint8),
        ("endpoint", ctypes.POINTER(LibusbEndpointDescriptor)),
        ("extra", ctypes.POINTER(ctypes.c_uint8)),
        ("extra_length", ctypes.c_int),
    ]


class LibusbInterface(ctypes.Structure):
    _fields_ = [
        ("altsetting", ctypes.POINTER(LibusbInterfaceDescriptor)),
        ("num_altsetting", ctypes.c_int),
    ]


class LibusbConfigDescriptor(ctypes.Structure):
    _fields_ = [
        ("bLength", ctypes.c_uint8),
        ("bDescriptorType", ctypes.c_uint8),
        ("wTotalLength", ctypes.c_uint16),
        ("bNumInterfaces", ctypes.c_uint8),
        ("bConfigurationValue", ctypes.c_uint8),
        ("iConfiguration", ctypes.c_uint8),
        ("bmAttributes", ctypes.c_uint8),
        ("MaxPower", ctypes.c_uint8),
        ("interface", ctypes.POINTER(LibusbInterface)),
        ("extra", ctypes.POINTER(ctypes.c_uint8)),
        ("extra_length", ctypes.c_int),
    ]


def load_libusb() -> tuple[ctypes.CDLL, str]:
    candidates = [
        "/opt/homebrew/lib/libusb-1.0.dylib",
        "/usr/local/lib/libusb-1.0.dylib",
        "libusb-1.0.dylib",
        ctypes.util.find_library("usb-1.0") or "",
    ]
    last_err: Exception | None = None
    for cand in candidates:
        if not cand:
            continue
        try:
            lib = ctypes.CDLL(cand)
            lib.libusb_init.argtypes = [ctypes.POINTER(ctypes.c_void_p)]
            lib.libusb_init.restype = ctypes.c_int
            lib.libusb_exit.argtypes = [ctypes.c_void_p]
            lib.libusb_exit.restype = None
            lib.libusb_get_device_list.argtypes = [
                ctypes.c_void_p,
                ctypes.POINTER(ctypes.POINTER(ctypes.c_void_p)),
            ]
            lib.libusb_get_device_list.restype = ctypes.c_ssize_t
            lib.libusb_free_device_list.argtypes = [ctypes.POINTER(ctypes.c_void_p), ctypes.c_int]
            lib.libusb_free_device_list.restype = None
            lib.libusb_get_device_descriptor.argtypes = [
                ctypes.c_void_p,
                ctypes.POINTER(LibusbDeviceDescriptor),
            ]
            lib.libusb_get_device_descriptor.restype = ctypes.c_int
            lib.libusb_get_active_config_descriptor.argtypes = [
                ctypes.c_void_p,
                ctypes.POINTER(ctypes.POINTER(LibusbConfigDescriptor)),
            ]
            lib.libusb_get_active_config_descriptor.restype = ctypes.c_int
            lib.libusb_free_config_descriptor.argtypes = [ctypes.POINTER(LibusbConfigDescriptor)]
            lib.libusb_free_config_descriptor.restype = None
            lib.libusb_open.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p)]
            lib.libusb_open.restype = ctypes.c_int
            lib.libusb_close.argtypes = [ctypes.c_void_p]
            lib.libusb_close.restype = None
            lib.libusb_claim_interface.argtypes = [ctypes.c_void_p, ctypes.c_int]
            lib.libusb_claim_interface.restype = ctypes.c_int
            lib.libusb_release_interface.argtypes = [ctypes.c_void_p, ctypes.c_int]
            lib.libusb_release_interface.restype = ctypes.c_int
            lib.libusb_bulk_transfer.argtypes = [
                ctypes.c_void_p,
                ctypes.c_uint8,
                ctypes.c_char_p,
                ctypes.c_int,
                ctypes.POINTER(ctypes.c_int),
                ctypes.c_uint,
            ]
            lib.libusb_bulk_transfer.restype = ctypes.c_int
            return lib, cand
        except OSError as exc:
            last_err = exc
    raise RuntimeError(f"failed to load libusb-1.0: {last_err}")


def find_dbc_device(lib: ctypes.CDLL, ctx: ctypes.c_void_p, vid: int, pid: int) -> tuple[ctypes.c_void_p | None, list[tuple[int, int]]]:
    devs = ctypes.POINTER(ctypes.c_void_p)()
    cnt = lib.libusb_get_device_list(ctx, ctypes.byref(devs))
    if cnt < 0:
        return None, []
    found_dev = None
    seen: list[tuple[int, int]] = []
    try:
        for i in range(cnt):
            dev = devs[i]
            desc = LibusbDeviceDescriptor()
            if lib.libusb_get_device_descriptor(dev, ctypes.byref(desc)) == LIBUSB_SUCCESS:
                seen.append((desc.idVendor, desc.idProduct))
                if desc.idVendor == vid and desc.idProduct == pid and found_dev is None:
                    handle = ctypes.c_void_p()
                    rc = lib.libusb_open(dev, ctypes.byref(handle))
                    if rc == LIBUSB_SUCCESS:
                        found_dev = (dev, handle)
    finally:
        lib.libusb_free_device_list(devs, 1)
    return found_dev, seen


def discover_bulk_endpoints(lib: ctypes.CDLL, dev: ctypes.c_void_p) -> tuple[int, int, int]:
    ep_in = 0x81
    ep_out = 0x01
    iface_num = 0
    cfg = ctypes.POINTER(LibusbConfigDescriptor)()
    if lib.libusb_get_active_config_descriptor(dev, ctypes.byref(cfg)) == LIBUSB_SUCCESS and cfg:
        try:
            got_in = False
            got_out = False
            for i in range(cfg.contents.bNumInterfaces):
                iface = cfg.contents.interface[i]
                for a in range(iface.num_altsetting):
                    alt = iface.altsetting[a]
                    for e in range(alt.bNumEndpoints):
                        ep = alt.endpoint[e]
                        if (ep.bmAttributes & LIBUSB_TRANSFER_TYPE_MASK) == LIBUSB_TRANSFER_TYPE_BULK:
                            if ep.bEndpointAddress & LIBUSB_ENDPOINT_DIR_MASK:
                                if not got_in:
                                    ep_in = ep.bEndpointAddress
                                    iface_num = alt.bInterfaceNumber
                                    got_in = True
                            else:
                                if not got_out:
                                    ep_out = ep.bEndpointAddress
                                    iface_num = alt.bInterfaceNumber
                                    got_out = True
        finally:
            lib.libusb_free_config_descriptor(cfg)
    return iface_num, ep_in, ep_out


def main() -> int:
    ap = argparse.ArgumentParser(description="XUOS xHCI USB3 DbC serial console client.")
    ap.add_argument("--vid", type=lambda s: int(s, 0), default=DBC_VID, help="USB Vendor ID (default: 0x1D6B)")
    ap.add_argument("--pid", type=lambda s: int(s, 0), default=DBC_PID, help="USB Product ID (default: 0x0010)")
    ap.add_argument("--log", default="build/surface_dbc.log", help="Tee log path (default: build/surface_dbc.log)")
    ap.add_argument("--check", action="store_true", help="Verify libusb loading & list USB VID:PID presence, then exit.")
    args = ap.parse_args()

    lib, lib_path = load_libusb()
    ctx = ctypes.c_void_p()
    rc = lib.libusb_init(ctypes.byref(ctx))
    if rc != LIBUSB_SUCCESS:
        print(f"ERROR: libusb_init failed ({rc})", file=sys.stderr)
        return 1

    try:
        if args.check:
            devs = ctypes.POINTER(ctypes.c_void_p)()
            cnt = lib.libusb_get_device_list(ctx, ctypes.byref(devs))
            dbc_present = False
            if cnt >= 0:
                try:
                    for i in range(cnt):
                        desc = LibusbDeviceDescriptor()
                        if lib.libusb_get_device_descriptor(devs[i], ctypes.byref(desc)) == LIBUSB_SUCCESS:
                            if desc.idVendor == args.vid and desc.idProduct == args.pid:
                                dbc_present = True
                finally:
                    lib.libusb_free_device_list(devs, 1)
            print(
                f"DBC_CONSOLE CHECK OK libusb={lib_path} target={args.vid:04x}:{args.pid:04x} "
                f"usb_devices={max(cnt, 0)} dbc_attached={'yes' if dbc_present else 'no'}"
            )
            return 0

        log_path = Path(args.log)
        log_path.parent.mkdir(parents=True, exist_ok=True)
        print(f"[DBC] Waiting for XUOS xHCI DbC target {args.vid:04x}:{args.pid:04x} (libusb={lib_path})...")
        print(f"[DBC] Logging to {log_path} (Ctrl-C to exit)")
        with log_path.open("ab", buffering=0) as log_fh:
            while True:
                devs = ctypes.POINTER(ctypes.c_void_p)()
                cnt = lib.libusb_get_device_list(ctx, ctypes.byref(devs))
                handle = None
                dev_ptr = None
                if cnt >= 0:
                    try:
                        for i in range(cnt):
                            desc = LibusbDeviceDescriptor()
                            if lib.libusb_get_device_descriptor(devs[i], ctypes.byref(desc)) == LIBUSB_SUCCESS:
                                if desc.idVendor == args.vid and desc.idProduct == args.pid:
                                    h = ctypes.c_void_p()
                                    if lib.libusb_open(devs[i], ctypes.byref(h)) == LIBUSB_SUCCESS:
                                        handle = h
                                        dev_ptr = devs[i]
                                        break
                        if handle is not None and dev_ptr is not None:
                            iface, ep_in, ep_out = discover_bulk_endpoints(lib, dev_ptr)
                            lib.libusb_claim_interface(handle, iface)
                            print(f"[DBC] Connected! iface={iface} ep_in=0x{ep_in:02x} ep_out=0x{ep_out:02x}", flush=True)
                    finally:
                        lib.libusb_free_device_list(devs, 1)
                if handle is None:
                    time.sleep(0.25)
                    continue

                rx_buf = ctypes.create_string_buffer(4096)
                transferred = ctypes.c_int(0)
                try:
                    while True:
                        r = lib.libusb_bulk_transfer(handle, ep_in, rx_buf, 4096, ctypes.byref(transferred), 50)
                        if r == LIBUSB_SUCCESS and transferred.value > 0:
                            chunk = rx_buf.raw[: transferred.value]
                            sys.stdout.buffer.write(chunk)
                            sys.stdout.buffer.flush()
                            log_fh.write(chunk)
                        elif r == LIBUSB_ERROR_NO_DEVICE:
                            print("\n[DBC] Target disconnected; waiting for reconnect...", flush=True)
                            break
                        elif r not in (LIBUSB_SUCCESS, LIBUSB_ERROR_TIMEOUT):
                            print(f"\n[DBC] Bulk IN error {r}; retrying...", flush=True)
                            time.sleep(0.1)

                        rlist, _, _ = select.select([sys.stdin], [], [], 0.0)
                        if rlist:
                            line = sys.stdin.buffer.readline()
                            if not line:
                                break
                            tx_buf = ctypes.create_string_buffer(line, len(line))
                            tx_done = ctypes.c_int(0)
                            w = lib.libusb_bulk_transfer(handle, ep_out, tx_buf, len(line), ctypes.byref(tx_done), 500)
                            if w == LIBUSB_ERROR_NO_DEVICE:
                                print("\n[DBC] Target disconnected during write.", flush=True)
                                break
                except KeyboardInterrupt:
                    print("\n[DBC] Exiting.")
                    return 0
                finally:
                    lib.libusb_release_interface(handle, iface)
                    lib.libusb_close(handle)
    finally:
        lib.libusb_exit(ctx)


if __name__ == "__main__":
    raise SystemExit(main())
