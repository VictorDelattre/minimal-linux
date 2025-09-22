# Use the official Ubuntu 22.04 LTS as the base image
FROM ubuntu:22.04

# Prevent interactive prompts during package installation
ENV DEBIAN_FRONTEND=noninteractive

# Install dependencies and clean up
RUN apt-get update && apt-get install -y \
    build-essential \
    musl \
    musl-tools \
    libncurses-dev \
    bison \
    flex \
    libssl-dev \
    libelf-dev \
    grub-pc-bin \
    grub-efi-amd64-bin \
    xorriso \
    bc \
    cpio \
    mtools \
    kmod \
    bash \
    && rm -rf /var/lib/apt/lists/*

# Set the working directory to /root
WORKDIR /root

# Copy the build script into the container and make it executable
COPY build_kernel_iso.sh /root/build_kernel_iso.sh
RUN chmod +x /root/build_kernel_iso.sh

# Copy the pre-downloaded Linux kernel and BusyBox sources
COPY linux-6.5 /root/linux-6.5
COPY busybox-1.36.0 /root/busybox-1.36.0

# Create an output directory with appropriate permissions
RUN mkdir /output && chmod 777 /output

# Execute the build script when the container starts
CMD ["/bin/bash", "/root/build_kernel_iso.sh"]
