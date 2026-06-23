FROM debian:12-slim

ARG KUBECTL_VERSION=1.35.5
ARG KUBECTL_SHA256=90f75ea6ecc9ea5633262e1c0b83a40560003b30fc94a04cb099404fcef0c224

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    ca-certificates \
    curl \
    jq \
    less \
    vim \
    nano \
    sudo \
    dbus-x11 \
    x11-xserver-utils \
    xfce4 \
    xfce4-terminal \
    tigervnc-standalone-server \
    novnc \
    websockify \
    firefox-esr \
 && rm -rf /var/lib/apt/lists/*

RUN curl -fsSL "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/amd64/kubectl" -o /usr/local/bin/kubectl \
  && echo "${KUBECTL_SHA256}  /usr/local/bin/kubectl" | sha256sum -c - \
  && chmod +x /usr/local/bin/kubectl

# Create candidate user
RUN useradd -m -s /bin/bash candidate \
 && echo "candidate ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers \
 && mkdir -p /home/candidate/.kube \
 && chown -R candidate:candidate /home/candidate

# Setup symlink in noVNC directory so URL /desktop/ works correctly
RUN ln -sf /usr/share/novnc /usr/share/novnc/desktop

COPY jumphost/bashrc /home/candidate/.bashrc
COPY jumphost/motd /etc/motd
COPY remote-desktop/entrypoint.sh /usr/local/bin/desktop-entrypoint

RUN chmod +x /usr/local/bin/desktop-entrypoint \
 && chown candidate:candidate /home/candidate/.bashrc

USER candidate
WORKDIR /home/candidate

EXPOSE 6080

ENTRYPOINT ["/usr/local/bin/desktop-entrypoint"]
