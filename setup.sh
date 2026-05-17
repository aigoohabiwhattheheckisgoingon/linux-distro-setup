#!/bin/bash
# Setup script to recreate the Alpine Linux environment with VNC desktop
set -e

echo "=== Setting up Alpine Linux environment ==="

# 1. Install host dependencies
echo "Installing host packages..."
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
    tigervnc-standalone-server tigervnc-common \
    openbox xterm novnc websockify \
    google-chrome-stable 2>/dev/null || true

# Install Google Chrome if not present
if ! command -v google-chrome &>/dev/null; then
    echo "Installing Google Chrome..."
    wget -q https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb -O /tmp/chrome.deb
    sudo apt-get install -y /tmp/chrome.deb 2>/dev/null || true
    rm -f /tmp/chrome.deb
fi

# 2. Download Alpine Linux minirootfs
ALPINE_DIR="/workspaces/linux-distro"
ALPINE_VER="3.21.3"
ALPINE_ARCH="x86_64"

if [ ! -f "$ALPINE_DIR/bin/sh" ]; then
    echo "Downloading Alpine Linux $ALPINE_VER..."
    wget -q "https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/$ALPINE_ARCH/alpine-minirootfs-$ALPINE_VER-$ALPINE_ARCH.tar.gz" -O /tmp/alpine.tar.gz
    tar xzf /tmp/alpine.tar.gz -C "$ALPINE_DIR"
    rm -f /tmp/alpine.tar.gz
fi

# 3. Configure Alpine
echo "Configuring Alpine..."
sudo cp /etc/resolv.conf "$ALPINE_DIR/etc/resolv.conf"
sudo chroot "$ALPINE_DIR" /bin/sh -c "
    echo 'alpine-linux' > /etc/hostname
    echo 'UTC' > /etc/timezone
    echo '127.0.0.1	localhost alpine-linux' > /etc/hosts
    echo '::1		localhost alpine-linux' >> /etc/hosts
    sed -i 's|/bin/ash|/bin/bash|' /etc/passwd
    adduser -D -s /bin/bash user 2>/dev/null || true
    echo 'user ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/user
    apk update
    apk add bash vim git sudo wget curl tar gzip openssh-client coreutils util-linux findutils grep sed ncurses mandoc man-pages less tzdata chromium firefox w3m lynx xvfb openbox xterm tigervnc novnc
"

# 4. Set up VNC
echo "Setting up VNC desktop..."
mkdir -p ~/.vnc
printf 'alpine\nalpine\nn\n' | vncpasswd ~/.vnc/passwd 2>/dev/null || true

cat > ~/.vnc/xstartup << 'EOF'
#!/bin/bash
export DISPLAY=:1
xterm -geometry 80x24+10+10 &
sleep 2
google-chrome --no-sandbox --disable-gpu &
wait
EOF
chmod +x ~/.vnc/xstartup

# 5. Create helper commands
echo "Creating helper commands..."

sudo tee /usr/local/bin/alpine > /dev/null << 'CMD'
#!/bin/bash
sudo chroot /workspaces/linux-distro /bin/bash "$@"
CMD
sudo chmod +x /usr/local/bin/alpine

sudo tee /usr/local/bin/desktop > /dev/null << 'CMD'
#!/bin/bash
case "$1" in
  start)
    if ! pgrep -f Xtigervnc > /dev/null 2>&1; then
        vncserver :1 -geometry 1280x1024 -depth 24 -localhost no -SecurityTypes VncAuth -PasswordFile ~/.vnc/passwd
    fi
    if ! pgrep -f websockify > /dev/null 2>&1; then
        setsid ~/.local/bin/websockify --web /usr/share/novnc 6080 localhost:5901 > /tmp/novnc.log 2>&1
    fi
    echo "Desktop ready at http://localhost:6080"
    echo "VNC password: alpine"
    ;;
  stop)
    pkill -f websockify 2>/dev/null
    vncserver -kill :1 2>/dev/null
    echo "Desktop stopped"
    ;;
  status)
    ps aux | grep -E "Xtigervnc|websockify" | grep -v grep
    ;;
  *)
    echo "Usage: desktop {start|stop|status}"
    ;;
esac
CMD
sudo chmod +x /usr/local/bin/desktop

echo "=== Setup complete! ==="
echo "Run: desktop start"
echo "Then open: http://localhost:6080"
