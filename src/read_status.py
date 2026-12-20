"""Keep only client milestones, without request headers or pen events."""
import re
import sys
from urllib.parse import unquote

for line in sys.stdin:
    match = re.search(r'uri: /usb-status/(\d+)/([^, ]+)', line)
    if match:
        print(match[1], ascii(unquote(match[2])))
    elif "uri: /ws," in line:
        print("WebSocket request received")
