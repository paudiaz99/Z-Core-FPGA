#!/usr/bin/env python3
"""
Z-Core Bootloader Upload Tool v2.0 (Multi-Segment + SDRAM)

Sends one or more binary segments to the Z-Core bootloader over UART.
Supports baud rate negotiation, including a clock-matched 312500 baud mode.

Usage:
    # Single file (legacy-style, loads to 0x1000 by default):
    ./upload.py /dev/ttyUSB0 hello.bin

    # Single file to SDRAM:
    ./upload.py /dev/ttyUSB0 doom.bin --base 0x10000000

    # Multi-segment (DOOM code + WAD):
    ./upload.py /dev/ttyUSB0 --segments doom.bin@0x10000000 doom1.wad@0x12010000 --entry 0x10000000

    # With high-speed baud:
    ./upload.py /dev/ttyUSB0 --segments doom.bin@0x10000000 doom1.wad@0x12010000 --entry 0x10000000 --upload-baud 312500

No external dependencies -- uses only the Python standard library.
"""

import sys
import os
import struct
import time
import select
import argparse
import fcntl
import termios

# Protocol constants
SYNC_REQ = 0x5A
SYNC_ACK = 0xA5
ACK      = 0x06
NAK      = 0x15

# FPGA clock for baud divisor calculation
FPGA_CLK_HZ = 50_000_000

# Modem-control lines, for the host-driven CPU reset. The FPGA's host_rstn
# input (JP1 GPIO[10], PIN_W5) is active low with a weak pull-up; asserting
# DTR in software drives the adapter's DTR pin LOW, which holds the CPU in
# reset. See doc/HW_LOOP.md.
TIOCMBIS  = 0x5416          # set the given modem bits
TIOCMBIC  = 0x5417          # clear the given modem bits
TIOCM_DTR = 0x002
TIOCM_RTS = 0x004

RESET_LINES = {"dtr": TIOCM_DTR, "rts": TIOCM_RTS}

# "break" is the no-extra-pin option: the FPGA watches the existing uart_rx
# line and resets when it is held low past ~5 ms, which no legal frame can do
# (a stop bit always rearms it). Use this when the adapter exposes no spare
# modem line. Needs rtl/uart_break_reset.v in the bitstream.


def set_modem_line(fd, bit, asserted):
    """Assert or release one modem-control line."""
    fcntl.ioctl(fd, TIOCMBIS if asserted else TIOCMBIC, struct.pack("I", bit))


def release_reset(fd, line=TIOCM_DTR):
    """Let the CPU run. Linux asserts DTR/RTS on open, which would otherwise
    hold the board in reset for as long as the port is open."""
    set_modem_line(fd, line, False)


def pulse_break_reset(fd, settle=0.30):
    """Reset via a UART BREAK. tcsendbreak() holds the line low for roughly
    250 ms, far past the detector's ~5 ms threshold."""
    import termios
    termios.tcsendbreak(fd, 0)
    time.sleep(settle)
    termios.tcflush(fd, termios.TCIOFLUSH)


def pulse_reset(fd, line=TIOCM_DTR, hold=0.05, settle=0.20):
    """Reset the CPU and wait for the bootloader to reach its sync loop.

    The bootloader blocks in `while (uart_getc_blocking() != SYNC_REQ)` with no
    timeout, so after this returns the board sits waiting for the upload
    handshake indefinitely -- no race to win."""
    set_modem_line(fd, line, True)
    time.sleep(hold)
    set_modem_line(fd, line, False)
    time.sleep(settle)


def configure_port(fd, baud):
    """Configure serial port: 8N1, raw mode, given baud rate."""
    import termios

    baud_map = {
        9600:    termios.B9600,
        19200:   termios.B19200,
        38400:   termios.B38400,
        57600:   termios.B57600,
        115200:  termios.B115200,
        230400:  termios.B230400,
        460800:  termios.B460800,
    }
    if baud not in baud_map and baud != 312500:
        raise ValueError(f"Unsupported baud rate: {baud}. "
                         f"Supported: {sorted([*baud_map, 312500])}")
    baud_const = baud_map.get(baud, termios.B115200)

    attrs = termios.tcgetattr(fd)
    attrs[0] = 0                                          # Raw input
    attrs[1] = 0                                          # Raw output
    attrs[2] = termios.CS8 | termios.CREAD | termios.CLOCAL  # 8N1
    attrs[3] = 0                                          # No local flags
    attrs[4] = baud_const                                 # Input baud
    attrs[5] = baud_const                                 # Output baud
    attrs[6][termios.VMIN]  = 1
    attrs[6][termios.VTIME] = 50                          # 5s timeout
    termios.tcsetattr(fd, termios.TCSANOW, attrs)
    if baud == 312500:
        # Linux asm-generic termios2: 50 MHz / (16 * 10) is exact.
        # Unlike --fast's 460800 request, this avoids FPGA divider error.
        if not sys.platform.startswith("linux"):
            raise ValueError("312500 baud requires Linux termios2")
        state = bytearray(44)
        fcntl.ioctl(fd, 0x802C542A, state, True)  # TCGETS2
        cflag = struct.unpack_from("=I", state, 8)[0]
        struct.pack_into("=I", state, 8, (cflag & ~0x100F) | 0x1000)
        struct.pack_into("=II", state, 36, baud, baud)
        fcntl.ioctl(fd, 0x402C542B, state)  # TCSETS2, BOTHER
        fcntl.ioctl(fd, 0x802C542A, state, True)
        actual = struct.unpack_from("=II", state, 36)
        # PL2303 divisor quantization can report 312703 for this request.
        # Keep a conservative error limit; validate the link before bulk use.
        if any(abs(rate - baud) > baud * 0.005 for rate in actual):
            raise ValueError(f"Serial adapter rate {actual} exceeds 0.5% error")
        if actual != (baud, baud):
            print(f"Host baud  : input={actual[0]}, output={actual[1]}", flush=True)
    termios.tcflush(fd, termios.TCIOFLUSH)

    flags = fcntl.fcntl(fd, fcntl.F_GETFL)
    fcntl.fcntl(fd, fcntl.F_SETFL, flags & ~os.O_NONBLOCK)


def recv_byte(fd, timeout=5.0):
    """Read one byte with timeout. Returns int or raises TimeoutError."""
    r, _, _ = select.select([fd], [], [], timeout)
    if not r:
        raise TimeoutError("No response from device")
    data = os.read(fd, 1)
    if len(data) == 0:
        raise TimeoutError("Read returned 0 bytes")
    return data[0]


def write_all(fd, data):
    """A serial write can be short; never silently omit payload bytes."""
    remaining = memoryview(data)
    while remaining:
        sent = os.write(fd, remaining)
        if sent <= 0:
            raise OSError("Serial write made no progress")
        remaining = remaining[sent:]


def drain(fd, echo=True):
    """Read and optionally print all buffered data from the port."""
    output = b""
    while True:
        r, _, _ = select.select([fd], [], [], 0.1)
        if not r:
            break
        chunk = os.read(fd, 256)
        if not chunk:
            break
        output += chunk
    if echo and output:
        sys.stdout.buffer.write(output)
        sys.stdout.flush()
    return output


def capture_mode(fd, seconds, out=None, until=None):
    """Read UART for a fixed time, then return. For unattended loops."""
    print(f"\n--- Program Output ({seconds}s capture) ---", flush=True)
    buf = b""
    deadline = time.time() + seconds
    while time.time() < deadline:
        r, _, _ = select.select([fd], [], [], min(0.5, max(0.0, deadline - time.time())))
        if r:
            data = os.read(fd, 256)
            if data:
                buf += data
                sys.stdout.buffer.write(data)
                sys.stdout.flush()
                if until is not None and until.encode() in buf:
                    break
    print(f"\n--- Capture complete ({len(buf)} bytes) ---")
    if out:
        with open(out, "wb") as f:
            f.write(buf)
        print(f"--- Saved to {out} ---")
    return buf


def terminal_mode(fd):
    """Simple terminal: display serial output until Ctrl-C."""
    print("\n--- Program Output (Ctrl-C to exit) ---")
    try:
        while True:
            r, _, _ = select.select([fd], [], [], 0.5)
            if r:
                data = os.read(fd, 256)
                if data:
                    sys.stdout.buffer.write(data)
                    sys.stdout.flush()
    except KeyboardInterrupt:
        print("\n--- Disconnected ---")


def fpga_baud_div(baud):
    """Compute the FPGA UART baud divisor for a given baud rate."""
    return FPGA_CLK_HZ // (16 * baud)


def parse_segment(spec):
    """Parse 'file@address' or just 'file' (address defaults to None)."""
    if "@" in spec:
        path, addr_str = spec.rsplit("@", 1)
        addr = int(addr_str, 0)
    else:
        path = spec
        addr = None
    return path, addr


def format_size(n):
    """Human-readable byte size."""
    if n >= 1024 * 1024:
        return f"{n / (1024*1024):.1f} MB"
    if n >= 1024:
        return f"{n / 1024:.1f} KB"
    return f"{n} B"


def upload(fd, segments, entry_point, upload_baud):
    """
    Upload segments using the v2 multi-segment protocol.

    segments: list of (base_addr, data_bytes) tuples
    entry_point: address to jump to after upload
    upload_baud: baud rate for data transfer (0 = stay at 115200)
    """
    # --- Drain any bootloader banner ---
    print("--- Bootloader Output ---")
    time.sleep(0.3)
    drain(fd, echo=True)

    # --- Sync handshake ---
    synced = False
    for attempt in range(5):
        write_all(fd, bytes([SYNC_REQ]))
        try:
            resp = recv_byte(fd, timeout=2.0)
            if resp == SYNC_ACK:
                synced = True
                break
        except TimeoutError:
            pass
        drain(fd, echo=True)

    if not synced:
        print("\nError: no sync response from bootloader.")
        return False

    print("\n--- Upload ---")
    print("Sync       : OK")

    # --- Baud negotiation ---
    if upload_baud and upload_baud != 115200:
        baud_div = fpga_baud_div(upload_baud)
        actual_baud = FPGA_CLK_HZ // (16 * baud_div)
        print(f"Baud switch: {upload_baud} (div={baud_div}, actual={actual_baud})")
        write_all(fd, struct.pack("<I", baud_div))
        resp = recv_byte(fd, timeout=5.0)
        if resp != ACK:
            print(f"Error: baud negotiation failed (0x{resp:02X})")
            return False
        # Switch host baud and wait for bootloader to settle
        configure_port(fd, upload_baud)
        time.sleep(0.1)
        # The adapter can lose the unsolicited ready byte while changing
        # speed. The next solicited segment-count ACK verifies the new link;
        # payload/header/checksum acknowledgements remain mandatory.
        try:
            ready = recv_byte(fd, timeout=1.0) == ACK
        except TimeoutError:
            ready = False
        if not ready:
            print("Ready byte missed during baud switch; checking command ACK.")
            drain(fd, echo=False)
    else:
        # Send 0 = keep current baud
        write_all(fd, struct.pack("<I", 0))
        resp = recv_byte(fd, timeout=5.0)
        if resp != ACK:
            print(f"Error: baud ACK failed (0x{resp:02X})")
            return False

    # --- Segment count ---
    seg_count = len(segments)
    write_all(fd, bytes([seg_count]))
    resp = recv_byte(fd, timeout=5.0)
    if resp != ACK:
        print(f"Error: segment count rejected (0x{resp:02X})")
        drain(fd, echo=True)
        return False
    if upload_baud and upload_baud != 115200:
        print("Baud       : switched OK (segment-count ACK)")
    # Drain text output
    time.sleep(0.05)
    drain(fd, echo=True)

    # --- Send each segment ---
    total_bytes = sum(len(data) for _, data in segments)
    sent_bytes = 0

    for i, (base, data) in enumerate(segments):
        size = len(data)
        checksum = sum(data) & 0xFFFFFFFF

        print(f"Segment {i} : 0x{base:08X}  {format_size(size)}")

        # Send base + size
        write_all(fd, struct.pack("<II", base, size))
        resp = recv_byte(fd, timeout=5.0)
        if resp != ACK:
            print(f"  Error: header rejected (0x{resp:02X})")
            drain(fd, echo=True)
            return False
        # Drain text
        time.sleep(0.05)
        drain(fd, echo=True)

        # Send payload in chunks with progress
        chunk_size = 4096
        for offset in range(0, size, chunk_size):
            end = min(offset + chunk_size, size)
            write_all(fd, data[offset:end])
            termios.tcdrain(fd)
            sent_bytes += (end - offset)
            pct = 100.0 * sent_bytes / total_bytes
            print(f"\r  Progress : {pct:5.1f}%  ({format_size(sent_bytes)} / {format_size(total_bytes)})",
                  end="", flush=True)
        print()

        # Send checksum
        write_all(fd, struct.pack("<I", checksum))
        termios.tcdrain(fd)
        resp = recv_byte(fd, timeout=20.0)
        if resp == NAK:
            print(f"  Error: checksum mismatch!")
            time.sleep(0.1)
            drain(fd, echo=True)
            return False
        if resp != ACK:
            print(f"  Error: unexpected response 0x{resp:02X}")
            return False
        print(f"  Checksum : OK (0x{checksum:08X})")

    # --- Entry point ---
    write_all(fd, struct.pack("<I", entry_point))
    resp = recv_byte(fd, timeout=5.0)
    if resp != ACK:
        print(f"Error: entry point rejected (0x{resp:02X})")
        return False
    # Drain text (e.g. "Jump 0x...")
    time.sleep(0.1)
    drain(fd, echo=True)

    print(f"\nEntry      : 0x{entry_point:08X}")
    print("Upload complete. Program is running.")
    return True


def main():
    parser = argparse.ArgumentParser(
        description="Z-Core Bootloader Upload Tool v2.0 (Multi-Segment + SDRAM)",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""\
Examples:
  %(prog)s /dev/ttyUSB0 hello.bin                    # BRAM app (0x1000)
  %(prog)s /dev/ttyUSB0 test.bin --base 0x10000000   # Single SDRAM segment
  %(prog)s /dev/ttyUSB0 --segments doom.bin@0x10000000 doom1.wad@0x12010000 --entry 0x10000000
  %(prog)s /dev/ttyUSB0 --segments doom.bin@0x10000000 doom1.wad@0x12010000 --entry 0x10000000 --fast
""")

    parser.add_argument("port", help="Serial port (e.g. /dev/ttyUSB0)")
    parser.add_argument("binary", nargs="?", default=None,
                        help="Binary file for single-segment upload")
    parser.add_argument("--base", type=lambda x: int(x, 0), default=0x1000,
                        help="Load address for single-segment mode (default: 0x1000)")
    parser.add_argument("--segments", nargs="+", metavar="FILE@ADDR",
                        help="Multi-segment: file@address pairs")
    parser.add_argument("--entry", type=lambda x: int(x, 0), default=None,
                        help="Entry point address (default: base of first segment)")
    parser.add_argument("--baud", type=int, default=115200,
                        help="Initial baud rate (default: 115200)")
    parser.add_argument("--fast", action="store_true",
                        help="Switch to 460800 baud after sync")
    parser.add_argument("--upload-baud", type=int, default=None,
                        help="Baud rate for data transfer (overrides --fast)")
    parser.add_argument("--console-baud", type=int, default=None,
                        help="Switch host baud after upload (Linux uses 115200)")
    parser.add_argument("--no-terminal", "-n", action="store_true",
                        help="Exit after upload instead of monitoring UART")
    parser.add_argument("--reset", action="store_true",
                        help="Pulse the host reset line before uploading "
                             "(needs host_rstn wired -- see doc/HW_LOOP.md)")
    parser.add_argument("--reset-line", choices=sorted(RESET_LINES) + ["break"],
                        default="break",
                        help="How to reset: 'break' needs no extra wiring (default), "
                             "'dtr'/'rts' drive the host_rstn pin")
    parser.add_argument("--capture", type=float, metavar="SECONDS",
                        help="After upload, capture UART for N seconds then exit")
    parser.add_argument("--capture-file", metavar="PATH",
                        help="Also write the captured UART output to PATH")
    parser.add_argument("--capture-until", metavar="TEXT",
                        help="End capture early after receiving this complete text")
    args = parser.parse_args()

    # Build segment list
    segments = []
    if args.segments:
        for spec in args.segments:
            path, addr = parse_segment(spec)
            if addr is None:
                print(f"Error: segment '{spec}' must have @address")
                sys.exit(1)
            with open(path, "rb") as f:
                data = f.read()
            # Pad to 4-byte boundary
            while len(data) % 4:
                data += b"\x00"
            segments.append((addr, data))
    elif args.binary:
        with open(args.binary, "rb") as f:
            data = f.read()
        while len(data) % 4:
            data += b"\x00"
        if len(data) == 0:
            print("Error: binary file is empty.")
            sys.exit(1)
        segments.append((args.base, data))
    else:
        parser.print_help()
        sys.exit(1)

    # Determine entry point
    entry_point = args.entry if args.entry is not None else segments[0][0]

    # Determine upload baud
    if args.upload_baud:
        upload_baud = args.upload_baud
    elif args.fast:
        upload_baud = 460800
    else:
        upload_baud = 0  # Stay at initial baud

    # Print summary
    total = sum(len(d) for _, d in segments)
    print("Z-Core Upload Tool v2.0")
    print(f"  Port   : {args.port} @ {args.baud} baud")
    if upload_baud:
        print(f"  Upload : {upload_baud} baud (after sync)")
    print(f"  Total  : {format_size(total)} in {len(segments)} segment(s)")
    for i, (base, data) in enumerate(segments):
        print(f"    [{i}] 0x{base:08X}  {format_size(len(data))}")
    print(f"  Entry  : 0x{entry_point:08X}")
    print()

    # Open port at initial baud
    fd = os.open(args.port, os.O_RDWR | os.O_NOCTTY)
    configure_port(fd, args.baud)

    if args.reset:
        print(f"  Reset  : {args.reset_line}")
        if args.reset_line == "break":
            pulse_break_reset(fd)
        else:
            pulse_reset(fd, RESET_LINES[args.reset_line])
    if args.reset_line != "break":
        # Opening the port asserts DTR/RTS; if host_rstn is wired that would
        # pin the CPU in reset for the whole session.
        release_reset(fd, RESET_LINES[args.reset_line])

    try:
        ok = upload(fd, segments, entry_point, upload_baud)
        if not ok:
            sys.exit(1)

        if args.console_baud is not None:
            configure_port(fd, args.console_baud)

        if args.capture is not None:
            capture_mode(fd, args.capture, args.capture_file, args.capture_until)
        elif not args.no_terminal:
            terminal_mode(fd)
    finally:
        os.close(fd)


if __name__ == "__main__":
    main()
