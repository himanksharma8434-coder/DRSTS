"""Launch script for the bitmsg Relief Package FastAPI backend."""

import os
from pathlib import Path
import socket
import sys

import uvicorn

ROOT_DIR = Path(__file__).resolve().parent.parent
if str(ROOT_DIR) not in sys.path:
    sys.path.insert(0, str(ROOT_DIR))


def _lan_ipv4_addresses() -> list[str]:
    ips: list[str] = []
    try:
        hostname = socket.gethostname()
        for info in socket.getaddrinfo(hostname, None, socket.AF_INET):
            ip = info[4][0]
            if ip and not ip.startswith('127.'):
                ips.append(ip)
    except OSError:
        pass
    return sorted(set(ips))


if __name__ == '__main__':
    host = os.environ.get('HOST', '0.0.0.0')
    port = int(os.environ.get('PORT', '8000'))

    print('\n=== bitmsg Relief Package Backend ===')
    print(f'Local (Windows app / adb reverse): http://127.0.0.1:{port}')
    for ip in _lan_ipv4_addresses():
        print(f'Wi-Fi LAN (Android phone):         http://{ip}:{port}')
    print(f'USB Android shortcut:              adb reverse tcp:{port} tcp:{port}')
    print(f'Interactive API docs:              http://127.0.0.1:{port}/docs\n')

    uvicorn.run('backend.app:app', host=host, port=port, reload=False)
