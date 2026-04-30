#!/bin/bash

# Kubernetes Worker Node Reset Script
# For nodes: node1savan (172.16.4.41), node2savan (172.16.4.42)

set -e

echo "=========================================="
echo "Kubernetes Worker Node Reset Script"
echo "Node: $(hostname)"
echo "IP: $(hostname -I | awk '{print $1}')"
echo "=========================================="

# Function to check if command exists
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Function to safely stop services
stop_service() {
    if systemctl is-active --quiet "$1"; then
        echo "Stopping $1..."
        sudo systemctl stop "$1"
    else
        echo "$1 is not running"
    fi
}

# Function to safely remove files/directories
remove_path() {
    if [ -e "$1" ]; then
        echo "Removing $1..."
        sudo rm -rf "$1"
    else
        echo "$1 does not exist"
    fi
}

# Function to remove Kubernetes binaries
remove_k8s_binaries() {
    echo "Removing Kubernetes binaries..."
    
    # Remove kubectl, kubeadm, kubelet from /usr/bin
    for binary in kubectl kubeadm kubelet; do
        if [ -f "/usr/bin/$binary" ]; then
            echo "Removing /usr/bin/$binary..."
            sudo rm -f "/usr/bin/$binary"
        else
            echo "/usr/bin/$binary not found"
        fi
        
        if [ -f "/usr/local/bin/$binary" ]; then
            echo "Removing /usr/local/bin/$binary..."
            sudo rm -f "/usr/local/bin/$binary"
        else
            echo "/usr/local/bin/$binary not found"
        fi
    done
    
    # Remove kubelet service files
    remove_path "/etc/systemd/system/kubelet.service"
    remove_path "/etc/systemd/system/kubelet.service.d"
    remove_path "/usr/lib/systemd/system/kubelet.service"
    remove_path "/usr/lib/systemd/system/kubelet.service.d"
    
    # Reload systemd
    sudo systemctl daemon-reload
}

echo ""
echo "Step 1: Stopping Kubernetes services..."
stop_service kubelet
stop_service docker

echo ""
echo "Step 2: Resetting kubeadm..."
if command_exists kubeadm; then
    sudo kubeadm reset -f --cri-socket unix:///run/containerd/containerd.sock
else
    echo "kubeadm not found, skipping reset"
fi

echo ""
echo "Step 3: Cleaning up CNI configuration..."
remove_path "/etc/cni/net.d/"
remove_path "/var/lib/cni/"

echo ""
echo "Step 4: Cleaning up iptables rules..."
echo "Flushing iptables rules..."
sudo iptables -F
sudo iptables -t nat -F
sudo iptables -t mangle -F
sudo iptables -t filter -F
sudo iptables -X
sudo iptables -t nat -X
sudo iptables -t mangle -X

echo ""
echo "Step 5: Cleaning up kubelet data..."
remove_path "/var/lib/kubelet/*"
remove_path "/etc/kubernetes/"
remove_path "$HOME/.kube/config"

echo ""
echo "Step 6: Cleaning up Longhorn data (if present)..."
remove_path "/var/lib/longhorn/replicas"
remove_path "/var/lib/longhorn/"

echo ""
echo "Step 7: Cleaning up network interfaces..."
echo "Removing CNI network interfaces..."
sudo ip link del cni0 2>/dev/null || echo "cni0 interface not found"
sudo ip link del flannel.1 2>/dev/null || echo "flannel.1 interface not found"
sudo ip link del flannel-v6.1 2>/dev/null || echo "flannel-v6.1 interface not found"

echo ""
echo "Step 8: Cleaning up container runtime..."
if command_exists crictl; then
    echo "Removing dangling container images..."
    sudo crictl -i unix:///run/containerd/containerd.sock -r unix:///run/containerd/containerd.sock rmi -q || true
fi

echo ""
echo "Step 9: Restarting container runtime..."
sudo systemctl restart containerd

echo ""
echo "Step 10: Removing Kubernetes binaries..."
remove_k8s_binaries

echo ""
echo "Step 11: Starting kubelet service..."
sudo systemctl start kubelet

echo ""
echo "Step 12: Updating system limits..."
echo "Updating system limits for Kubernetes..."
{
    echo "* soft nofile 65536"
    echo "* hard nofile 65536"
    echo "* soft nproc 32768"
    echo "* hard nproc 32768"
} | sudo tee -a /etc/security/limits.conf

echo ""
echo "Step 13: Final cleanup..."
# Clean up any remaining Kubernetes processes
echo "Checking for remaining Kubernetes processes..."
ps aux | grep kubelet || echo "No kubelet processes found"
ps aux | grep containerd || echo "No containerd processes found"

echo ""
echo "Step 14: Verification..."
echo "Verifying cleanup..."
if command_exists kubectl; then
    echo "kubectl still exists, checking cluster status..."
    kubectl get nodes 2>/dev/null || echo "kubectl cannot connect to cluster (expected)"
else
    echo "kubectl not found (expected)"
fi

echo ""
echo "=========================================="
echo "Worker Node Reset Complete!"
echo "Node: $(hostname)"
echo "Time: $(date)"
echo "=========================================="

echo ""
echo "This worker node has been reset."
