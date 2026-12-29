# W603E EC flash updater replica

This is a small static AArch64 Linux implementation of the relevant `zte_ec_update_tool` I2C flow. It is intended for the W603E initramfs console (`COM6`, 115200 8N1), with the EC at `/dev/i2c-2`, address `0x5B`.

## Safety boundary

- The official `dock.bin` target is exactly `0xE000` bytes and contains version `20240301`.
- The updater erases/verifies addresses `0x0000..0xDFFF` only; it snapshots the first 16 bytes at `0xE000` and refuses to send reset if those bytes changed.
- Never modify this boundary to include `0xE000` or above. Keep stable external power throughout a write.
- `--check` only reads the EC's Flash ID, XDATA status and boot-block prefix. It does not erase/program flash.
- `--flash` reproduces the vendor block flow, verifies every programmed 1-KiB block and then verifies the entire 56-KiB image before sending reset `[0x5A,0xA5]`.
- First block at `0x0000` is written and read-verified before the loop continues. Any I2C/status/compare error aborts immediately without reset.

## Build (WSL Debian)

```sh
GCC=/root/work/W603E-Linux/sdk/prebuilts/gcc/linux-x86/aarch64/gcc-arm-10.3-2021.07-x86_64-aarch64-none-linux-gnu/bin/aarch64-none-linux-gnu-gcc
"$GCC" -Os -Wall -Wextra -Werror -ffreestanding -fno-builtin \
  -fno-stack-protector -fno-pie -nostdlib -static \
  -Wl,-e,_start -Wl,--build-id=none ecflash.c -o ecflash
```

The resulting binary has no libc/dynamic dependencies. Upload it and the firmware into the target initramfs, verify their SHA-256, then run:

```sh
/tmp/ecflash --check
/tmp/ecflash --flash /tmp/dock.bin
```

The second command is destructive. Run it only after the image hash/size and external power are confirmed.

## Protocol mapping

The implementation follows IDA findings for `main`, `do_erase_sector`, `do_program_sector_fast`, `do_verify_sector`, `ite_i2c_pre_define_cmd_read`, and `ite_i2c_pre_define_cmd_fastread`: 1-KiB address stride, `0x06` enable, `0xD7` erase, `0xAD` program, 4x256-byte reads for compare, `0x04` disable, and reset2 `[0x5A,0xA5]`. Its raw 1024-byte data message preserves the vendor's `src+1` pointer and temporary `src[1]=0xAD` behavior.