> Copyright © 2025 Victor Delattre — Restrictive Source-Available (RSAL-VD-1.0). **NOT open source.**
> See `LICENSE` for terms. View/run locally allowed; **redistribution & commercial use prohibited**.
> Contact the author for special agreements.

# Minimal Linux Experimentation

## Overview

This project explores building a minimal Linux system from scratch with a custom kernel and initramfs.
It includes the integration of a **custom Linux kernel system call**, a **statically linked BusyBox (musl)** environment, and a lightweight bootable ISO image.
Please read the [LICENSE](LICENSE) first.

## Technologies
- **Linux Kernel 6.5** — compiled from source
- **BusyBox 1.36.0** — statically linked with musl
- **musl-gcc** — for static builds
- **Docker** — isolated build environment
- **GRUB** — bootloader
- **CPIO + xorriso** — initramfs and ISO creation

## What Was Done
- Built and configured a Linux kernel entirely from source.
- Added a **custom system call** (`my_syscall`) printing to the kernel log.
- Compiled and embedded a **C test program** to call the new syscall.
- Created a minimal initramfs with statically linked BusyBox and init scripts.
- Automated the process with shell scripts and Docker, producing a **bootable ISO**.

## Run Locally
```bash
./run_docker.sh
````

This will build the custom kernel, BusyBox, and output a bootable ISO (`output/custom_kernel.iso`) ready to run in a VM.
