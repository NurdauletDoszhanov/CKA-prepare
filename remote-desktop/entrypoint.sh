#!/usr/bin/env bash
set -euo pipefail

shared_kubeconfig="${SHARED_KUBECONFIG:-/home/candidate/.kube-shared/config}"
kubeconfig="${KUBECONFIG:-/home/candidate/.kube/config}"
while [ ! -s "$shared_kubeconfig" ]; do
  echo "waiting for kubeconfig at $shared_kubeconfig"
  sleep 2
done

mkdir -p "$(dirname "$kubeconfig")"
cp "$shared_kubeconfig" "$kubeconfig"
chmod 600 "$kubeconfig"

# Ensure clean state for display :1
vncserver -kill :1 >/dev/null 2>&1 || true
rm -f /tmp/.X1-lock /tmp/.X11-unix/X1 || true

# Setup VNC configuration
mkdir -p "$HOME/.vnc"
echo "secret" | vncpasswd -f > "$HOME/.vnc/passwd"
chmod 600 "$HOME/.vnc/passwd"

cat > "$HOME/.vnc/xstartup" <<'EOF'
#!/bin/sh
unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS
[ -x /etc/vnc/xstartup ] && exec /etc/vnc/xstartup
[ -r $HOME/.Xresources ] && xrdb $HOME/.Xresources
vncconfig -iconic &
dbus-launch --exit-with-session startxfce4
EOF
chmod +x "$HOME/.vnc/xstartup"

# Start VNC server (display :1, port 5901)
echo "Starting VNC server on display :1..."
vncserver :1 -geometry 1280x800 -depth 24 -localhost no

# Start websockify (proxying websocket connections on 6080 to VNC on 5901)
echo "Starting websockify on port 6080..."
exec websockify --web /usr/share/novnc 6080 localhost:5901
