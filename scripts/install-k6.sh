#!/usr/bin/env bash
# install-k6.sh — Install k6 load testing tool
# Usage: bash scripts/install-k6.sh

set -euo pipefail

echo "=== k6 Installer ==="

if command -v k6 &>/dev/null; then
  echo "k6 is already installed: $(k6 version)"
  exit 0
fi

OS="$(uname -s)"
ARCH="$(uname -m)"

case "$OS" in
  Darwin)
    if command -v brew &>/dev/null; then
      echo "Installing k6 via Homebrew..."
      brew install k6
    else
      echo "Homebrew not found. Install Homebrew first: https://brew.sh"
      exit 1
    fi
    ;;
  Linux)
    echo "Detecting Linux distribution..."
    if [ -f /etc/debian_version ]; then
      echo "Debian/Ubuntu detected — installing via apt..."
      sudo gpg -k
      sudo gpg --no-default-keyring \
        --keyring /usr/share/keyrings/k6-archive-keyring.gpg \
        --keyserver hkp://keyserver.ubuntu.com:80 \
        --recv-keys C5AD17C747E3415A3642D57D77C6C491D6AC1D69
      echo "deb [signed-by=/usr/share/keyrings/k6-archive-keyring.gpg] https://dl.k6.io/deb stable main" \
        | sudo tee /etc/apt/sources.list.d/k6.list
      sudo apt-get update
      sudo apt-get install k6
    elif [ -f /etc/redhat-release ]; then
      echo "RHEL/CentOS/Fedora detected — installing via dnf..."
      sudo dnf install https://dl.k6.io/rpm/repo.rpm
      sudo dnf install k6
    else
      echo "Unknown Linux — downloading binary directly..."
      if [ "$ARCH" = "x86_64" ]; then
        K6_ARCH="amd64"
      elif [ "$ARCH" = "aarch64" ]; then
        K6_ARCH="arm64"
      else
        echo "Unsupported architecture: $ARCH"
        exit 1
      fi
      K6_VERSION="v0.49.0"
      K6_URL="https://github.com/grafana/k6/releases/download/${K6_VERSION}/k6-${K6_VERSION}-linux-${K6_ARCH}.tar.gz"
      echo "Downloading k6 $K6_VERSION from $K6_URL..."
      curl -L "$K6_URL" | tar -xz
      sudo mv "k6-${K6_VERSION}-linux-${K6_ARCH}/k6" /usr/local/bin/k6
      rm -rf "k6-${K6_VERSION}-linux-${K6_ARCH}"
    fi
    ;;
  *)
    echo "Unsupported OS: $OS"
    echo "Install k6 manually from: https://k6.io/docs/getting-started/installation/"
    exit 1
    ;;
esac

echo ""
echo "Installation complete:"
k6 version
