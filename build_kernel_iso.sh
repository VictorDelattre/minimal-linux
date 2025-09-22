#!/bin/bash

# Exit immediately if a command exits with a non-zero status
set -e

# Variables
KERNEL_VERSION="6.5"
KERNEL_SRC_DIR="$HOME/linux-$KERNEL_VERSION"
BUSYBOX_VERSION="1.36.0"
BUSYBOX_SRC_DIR="$HOME/busybox-$BUSYBOX_VERSION"
ISO_ROOT="$HOME/iso_root"
INITRAMFS_DIR="$ISO_ROOT/initramfs"
BOOT_DIR="$ISO_ROOT/boot"
GRUB_DIR="$BOOT_DIR/grub"
ISO_NAME="/output/custom_kernel.iso"
LOG_FILE="/output/log.txt"
SYSCALL_NUM=""

# Trap to catch errors and log them
trap 'echo "An error occurred. Check the log at $LOG_FILE"; exit 1;' ERR

# Function to initialize log file
initialize_log() {
    # Ensure output directory exists before logging
    mkdir -p "$(dirname "$LOG_FILE")"

    echo "===== Build Log =====" > "$LOG_FILE"
    echo "Build started at $(date)" >> "$LOG_FILE"
    echo "" >> "$LOG_FILE"
}

# Function to append messages to log
log() {
    echo "$1" >> "$LOG_FILE"
}

# Function to add a custom system call to the kernel source code
add_custom_syscall() {
    log "Adding custom system call to the kernel source code..."

    # Add the system call implementation in kernel/sys.c
    cat << 'EOF' >> $KERNEL_SRC_DIR/kernel/sys.c

SYSCALL_DEFINE0(my_syscall)
{
    printk(KERN_EMERG "This is a custom system call, created by Victor Gilles Delattre (Student ID: 61347092S).\n");
    return 0;
}
EOF

    # Dynamically assign the syscall number
    SYS_CALL_TABLE="$KERNEL_SRC_DIR/arch/x86/entry/syscalls/syscall_64.tbl"
    LAST_NUM=$(awk 'NF && $1+0==$1 {num=$1} END {print num}' "$SYS_CALL_TABLE")
    SYSCALL_NUM=$((LAST_NUM + 1))

    # Add the system call to arch/x86/entry/syscalls/syscall_64.tbl
    echo "$SYSCALL_NUM common my_syscall sys_my_syscall" >> "$SYS_CALL_TABLE"

    # Add the syscall prototype to include/linux/syscalls.h if not already present
    SYSCALLS_HEADER="$KERNEL_SRC_DIR/include/linux/syscalls.h"
    if ! grep -q "asmlinkage long sys_my_syscall" "$SYSCALLS_HEADER"; then
        # Insert the prototype before the last line (before #endif)
        sed -i '/#endif/i asmlinkage long sys_my_syscall(void);' "$SYSCALLS_HEADER"
    fi

    log "Custom system call added with syscall number $SYSCALL_NUM"
}

# Function to configure the kernel
configure_kernel() {
    cd "$KERNEL_SRC_DIR"
    if [ -f ".config" ]; then
        log "Using existing .config file."
    else
        log "Using x86_64_defconfig to generate .config"
        make x86_64_defconfig >> "$LOG_FILE" 2>&1
        log "Configuring kernel..."
        yes "" | make olddefconfig >> "$LOG_FILE" 2>&1
    fi
}

# Function to compile the kernel
compile_kernel() {
    cd "$KERNEL_SRC_DIR"
    log "Compiling the kernel..."
    make -j$(nproc)
    log "Installing modules..."
    make modules_install >> "$LOG_FILE" 2>&1
    log "Installing the kernel..."
    make install >> "$LOG_FILE" 2>&1
    log "Kernel compilation and installation completed."
}

# Function to set up ISO directory structure
setup_iso_structure() {
    log "Setting up ISO directory structure..."
    mkdir -p "$BOOT_DIR/grub"
    cp "$KERNEL_SRC_DIR/arch/x86/boot/bzImage" "$BOOT_DIR/vmlinuz"
    log "Kernel copied to $BOOT_DIR/vmlinuz."
}

# Function to build a statically linked BusyBox using musl
build_busybox() {
    log "Building statically linked BusyBox with musl..."

    cd "$BUSYBOX_SRC_DIR"

    # Set Compiler Flags for Static Linking with musl
    export CC=musl-gcc
    export CFLAGS="-static"
    export LDFLAGS="-static"

    # Configure BusyBox for static build
    make defconfig
    sed -i 's/# CONFIG_STATIC is not set/CONFIG_STATIC=y/' .config

    # Disable Features that Require Dynamic Libraries
    # Disable DNS resolution (resolv)
    sed -i 's/CONFIG_FEATURE_RESOLV=y/# CONFIG_FEATURE_RESOLV is not set/' .config

    # Disable math functions that require libm
    sed -i 's/CONFIG_FEATURE_MATH=y/# CONFIG_FEATURE_MATH is not set/' .config

    # Compile BusyBox
    make -j$(nproc) busybox

    # Verify that BusyBox is statically linked
    if ldd busybox >/dev/null 2>&1; then
        log "Error: BusyBox is not statically linked."
        exit 1
    else
        log "BusyBox is statically linked."
    fi

    # Ensure initramfs bin directory exists
    mkdir -p "$INITRAMFS_DIR/bin"

    # Copy the statically linked BusyBox binary to the initramfs
    cp busybox "$INITRAMFS_DIR/bin/busybox"
    chmod +x "$INITRAMFS_DIR/bin/busybox"

    log "Statically linked BusyBox built with musl and copied to initramfs."
}

# Function to compile the test program and include it in the initramfs
compile_test_program() {
    log "Compiling test program..."

    cd "$HOME"
    cat << EOF > test_my_syscall.c
#include <unistd.h>
#include <stdio.h>

int main()
{
    long res = syscall($SYSCALL_NUM);
    printf("System call returned %ld\n", res);
    return 0;
}
EOF

    # Use musl-gcc to compile a statically linked binary
    musl-gcc -static -o test_my_syscall test_my_syscall.c
    if [ $? -ne 0 ]; then
        log "Failed to compile test program."
        exit 1
    fi
    log "Test program compiled successfully."

    # Ensure initramfs bin directory exists
    mkdir -p "$INITRAMFS_DIR/bin"

    # Copy the test program into the initramfs
    cp test_my_syscall "$INITRAMFS_DIR/bin/"
    chmod +x "$INITRAMFS_DIR/bin/test_my_syscall"

    log "Test program added to initramfs."
}

# Function to create initramfs with BusyBox
create_initramfs() {
    log "Creating initramfs..."
    mkdir -p "$INITRAMFS_DIR"
    cd "$INITRAMFS_DIR"

    # Create necessary directories
    mkdir -p bin sbin etc proc sys dev tmp

    # Copy the statically linked BusyBox binary to the initramfs
    cp "$BUSYBOX_SRC_DIR/busybox" "$INITRAMFS_DIR/bin/busybox"
    chmod +x "$INITRAMFS_DIR/bin/busybox"

    # Change directory to bin to create symlinks
    cd bin

    # Automatically create symlinks for all available BusyBox applets
    log "Creating symlinks for BusyBox applets..."
    for applet in $(../bin/busybox --list); do
        ln -s busybox "$applet"
        log "Created symlink: $applet -> busybox"
    done

    log "BusyBox applets installed as relative symlinks in $INITRAMFS_DIR/bin."

    # Return to initramfs root directory
    cd "$INITRAMFS_DIR"

# Create init script
cat << 'EOF' > init
#!/bin/sh
# Mount necessary filesystems
mount -t proc proc /proc
mount -t sysfs sys /sys

# Create device nodes
mknod -m 622 /dev/console c 5 1
mknod -m 666 /dev/null c 1 3
mknod -m 666 /dev/tty c 5 0

echo "Hello from custom kernel with BusyBox!" > /dev/console

# Start a shell
exec /bin/sh
EOF

    chmod +x init

    # Create a minimal /etc/passwd
    echo "root:x:0:0:root:/root:/bin/sh" > etc/passwd

    # Create a minimal /etc/group
    echo "root:x:0:" > etc/group

    # Create device nodes with correct permissions
    mknod -m 622 dev/console c 5 1
    mknod -m 666 dev/null c 1 3

    # Create temporary directory
    mkdir -p tmp

    # Create minimal initramfs
    find . | cpio -H newc -o | gzip > "$BOOT_DIR/initramfs.gz"
    log "Initramfs created at $BOOT_DIR/initramfs.gz."
}

# Function to create grub configuration
create_grub_config() {
    log "Creating GRUB configuration..."
    cat << 'EOF' > "$GRUB_DIR/grub.cfg"
set timeout=5
set default=0

menuentry "Custom Linux Kernel" {
    linux /boot/vmlinuz init=/init
    initrd /boot/initramfs.gz
}
EOF
    log "GRUB configuration created at $GRUB_DIR/grub.cfg."
}

# Function to install bootloader files
install_grub_bootloader() {
    log "Installing GRUB bootloader..."
    grub-mkstandalone \
        --format=x86_64-efi \
        --output="$ISO_ROOT/boot/grub/bootx64.efi" \
        --locales="" \
        --fonts="" \
        "boot/grub/grub.cfg=$GRUB_DIR/grub.cfg" >> "$LOG_FILE" 2>&1

    log "GRUB bootloader installed."
}

# Function to create the bootable ISO
create_bootable_iso() {
    log "Creating bootable ISO..."
    grub-mkrescue -o "$ISO_NAME" "$ISO_ROOT" --compress=xz >> "$LOG_FILE" 2>&1
    log "Bootable ISO created at $ISO_NAME."
}

# Function to perform tests and log results
perform_tests() {
    log "===== Running Tests ====="

    # Test 1: Check if /init exists
    if [ -f "init" ]; then
        log "Test 1: /init exists: PASSED"
    else
        log "Test 1: /init exists: FAILED"
    fi

    # Test 2: Check if /init is executable
    if [ -x "init" ]; then
        log "Test 2: /init is executable: PASSED"
    else
        log "Test 2: /init is executable: FAILED"
    fi

    # Test 3: Check if /bin/busybox exists
    if [ -f "bin/busybox" ]; then
        log "Test 3: /bin/busybox exists: PASSED"
    else
        log "Test 3: /bin/busybox exists: FAILED"
    fi

    # Test 4: Check if /bin/busybox is executable
    if [ -x "bin/busybox" ]; then
        log "Test 4: /bin/busybox is executable: PASSED"
    else
        log "Test 4: /bin/busybox is executable: FAILED"
    fi

    # Test 5: Check symlink target for bin/sh
    local symlink_sh_target
    symlink_sh_target=$(readlink "bin/sh")
    if [ "$symlink_sh_target" == "busybox" ]; then
        log "Test 5: bin/sh symlink points to busybox: PASSED"
    else
        log "Test 5: bin/sh symlink points to busybox: FAILED (points to $symlink_sh_target)"
    fi

    # Test 6: Check symlink target for bin/mount
    local symlink_mount_target
    symlink_mount_target=$(readlink "bin/mount")
    if [ "$symlink_mount_target" == "busybox" ]; then
        log "Test 6: bin/mount symlink points to busybox: PASSED"
    else
        log "Test 6: bin/mount symlink points to busybox: FAILED (points to $symlink_mount_target)"
    fi

    # Test 7: Check symlink target for bin/echo
    local symlink_echo_target
    symlink_echo_target=$(readlink "bin/echo")
    if [ "$symlink_echo_target" == "busybox" ]; then
        log "Test 7: bin/echo symlink points to busybox: PASSED"
    else
        log "Test 7: bin/echo symlink points to busybox: FAILED (points to $symlink_echo_target)"
    fi

    # Test 8: Check if /dev/console exists and is a character device
    if [ -c "dev/console" ]; then
        log "Test 8: /dev/console exists as a character device: PASSED"
    else
        log "Test 8: /dev/console exists as a character device: FAILED"
    fi

    # Test 9: Check if /dev/null exists and is a character device
    if [ -c "dev/null" ]; then
        log "Test 9: /dev/null exists as a character device: PASSED"
    else
        log "Test 9: /dev/null exists as a character device: FAILED"
    fi

    # Test 10: Check permissions of /dev/console
    local console_perms
    console_perms=$(stat -c "%a" "dev/console")
    if [ "$console_perms" == "622" ]; then
        log "Test 10: /dev/console permissions are correct (622): PASSED"
    else
        log "Test 10: /dev/console permissions are correct (622): FAILED (found $console_perms)"
    fi

    # Test 11: Check permissions of /dev/null
    local null_perms
    null_perms=$(stat -c "%a" "dev/null")
    if [ "$null_perms" == "666" ]; then
        log "Test 11: /dev/null permissions are correct (666): PASSED"
    else
        log "Test 11: /dev/null permissions are correct (666): FAILED (found $null_perms)"
    fi

    # Test 12: Check presence of /etc/passwd
    if [ -f "etc/passwd" ]; then
        log "Test 12: /etc/passwd exists: PASSED"
    else
        log "Test 12: /etc/passwd exists: FAILED"
    fi

    # Test 13: Check presence of /etc/group
    if [ -f "etc/group" ]; then
        log "Test 13: /etc/group exists: PASSED"
    else
        log "Test 13: /etc/group exists: FAILED"
    fi

    # Test 14: Check presence of /sys directory
    if [ -d "sys" ]; then
        log "Test 14: /sys directory exists: PASSED"
    else
        log "Test 14: /sys directory exists: FAILED"
    fi

    # Test 15: Check presence of /proc directory
    if [ -d "proc" ]; then
        log "Test 15: /proc directory exists: PASSED"
    else
        log "Test 15: /proc directory exists: FAILED"
    fi

    # Test 16: Check if BusyBox is statically linked
    if ldd bin/busybox >/dev/null 2>&1; then
        log "Test 16: BusyBox is statically linked: FAILED"
    else
        log "Test 16: BusyBox is statically linked: PASSED"
    fi

    # Test 17: Check for required shared libraries (only if BusyBox is dynamically linked)
    if ldd bin/busybox >/dev/null 2>&1; then
        local required_libs
        required_libs=$(ldd bin/busybox | awk '{print $3}' | grep -v '(')
        local missing_libs=""
        for lib in $required_libs; do
            if [ ! -f "$lib" ]; then
                missing_libs="$missing_libs $lib"
            fi
        done
        if [ -z "$missing_libs" ]; then
            log "Test 17: All required shared libraries are present: PASSED"
        else
            log "Test 17: Missing shared libraries:$missing_libs: FAILED"
        fi
    else
        log "Test 17: BusyBox is statically linked; skipping shared library checks."
    fi

    # Test 18: Attempt to execute /bin/sh and check for errors
    local output exec_error=0
    output=$(./bin/sh -c "echo TestShellExecution") || exec_error=1
    if [ "$exec_error" != "1" ] && [ "$output" == "TestShellExecution" ]; then
        log "Test 18: /bin/sh executes correctly: PASSED"
    else
        log "Test 18: /bin/sh execution failed: FAILED"
    fi

    # Test 19: Check if custom system call is present in the kernel
    log "Test 19: Checking if custom system call is present in the kernel..."
    if grep -q "sys_my_syscall" "$KERNEL_SRC_DIR/System.map"; then
        log "Test 19: Custom system call found in System.map: PASSED"
    else
        log "Test 19: Custom system call not found in System.map: FAILED"
    fi

    # Test 20: Check if test program is present in initramfs
    log "Test 20: Checking if test program is present in initramfs..."
    if [ -f "$INITRAMFS_DIR/bin/test_my_syscall" ]; then
        log "Test 20: Test program found in initramfs: PASSED"

        # Check if test program is executable
        if [ -x "$INITRAMFS_DIR/bin/test_my_syscall" ]; then
            log "Test 20: Test program is executable: PASSED"
        else
            log "Test 20: Test program is not executable: FAILED"
        fi
    else
        log "Test 20: Test program not found in initramfs: FAILED"
    fi

    # Test 21: Verify that the test program is statically linked
    log "Test 21: Checking if test program is statically linked..."
    if ldd "$INITRAMFS_DIR/bin/test_my_syscall" >/dev/null 2>&1; then
        log "Test 21: Test program is not statically linked: FAILED"
    else
        log "Test 21: Test program is statically linked: PASSED"
    fi

    log "===== End of Tests ====="
    echo "" >> "$LOG_FILE"
}

# Function to clean up
cleanup() {
    log "Cleaning up build directories."
    rm -rf "$KERNEL_SRC_DIR" "$ISO_ROOT" "$BUSYBOX_SRC_DIR"
    log "Cleanup completed."
}

# Main execution flow
main() {
    initialize_log
    add_custom_syscall
    configure_kernel
    compile_kernel
    setup_iso_structure
    build_busybox
    compile_test_program
    create_initramfs
    create_grub_config
    install_grub_bootloader
    create_bootable_iso
    perform_tests
    # Comment the next line to disable cleanup
    cleanup
    log "All steps completed successfully."
    echo "You can now use $ISO_NAME in a VirtualBox VM."
}

# Run the main function
main
