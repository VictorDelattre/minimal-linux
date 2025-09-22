#!/bin/bash

# docker stop $(docker ps -aq)
# docker rmi $(docker images -q)
# docker volume rm $(docker volume ls -q)
# docker network rm $(docker network ls -q)
# docker system prune -a --volumes

# Enable debug mode and exit on error
set -ex

# Remove all files in the output directory
sudo rm -f ./output/*

# Check if the Linux kernel source directory exists
if [ ! -d "linux-6.5" ]; then
    echo "Linux kernel source not found. Downloading..."
    wget https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.5.tar.xz
    echo "Extracting Linux kernel..."
    tar -xf linux-6.5.tar.xz
    echo "Removing Linux kernel tarball..."
    rm linux-6.5.tar.xz
else
    echo "Linux kernel source already exists. Skipping download."
fi

# Check if the BusyBox source directory exists
if [ ! -d "busybox-1.36.0" ]; then
    echo "BusyBox source not found. Downloading..."
    wget https://busybox.net/downloads/busybox-1.36.0.tar.bz2
    echo "Extracting BusyBox..."
    tar -xf busybox-1.36.0.tar.bz2
    echo "Removing BusyBox tarball..."
    rm busybox-1.36.0.tar.bz2
else
    echo "BusyBox source already exists. Skipping download."
fi

# Build the Docker image
docker build --network="host" -t custom-kernel-builder:latest .

# Run the Docker container with the output directory mounted
docker run --rm -v "$(pwd)/output:/output" custom-kernel-builder:latest
