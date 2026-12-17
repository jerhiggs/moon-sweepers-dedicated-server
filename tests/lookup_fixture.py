"""Disposable Windows CI TLS fixture. Never deployed to the public endpoint."""
import argparse
import json
import ssl
import time
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

p = argparse.ArgumentParser()
p.add_argument('--root', type=Path, required=True)
a = p.parse_args()

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        mode = (a.root / 'mode.txt').read_text().strip()
        with (a.root / 'requests.jsonl').open('a') as log:
            log.write(json.dumps({'mode': mode, 'path': self.path,
                                 'ua': self.headers.get('User-Agent'),
                                 'credentials': any(k in self.headers for k in ('Authorization', 'Cookie'))})+'\n')
        now = datetime.now(timezone.utc)
        data = dict(schema_version=1, ready=True, server_id='90071992547422265' if mode == 'A' else '90071992547464241',
                    app_id='5335510', build_id='27483193',
                    observed_at=now.isoformat(timespec='milliseconds').replace('+00:00', 'Z'),
                    expires_at=(now+timedelta(seconds=30)).isoformat(timespec='milliseconds').replace('+00:00', 'Z'))
        code = 200
        media = 'application/json'
        if mode == '503':
            code = 503
            data = dict(schema_version=1, ready=False, error='server_unavailable')
        elif mode == 'redirect':
            code = 302
        elif mode == 'stale':
            data['observed_at'] = (now-timedelta(seconds=150)).isoformat().replace('+00:00', 'Z')
            data['expires_at'] = (now-timedelta(seconds=120)).isoformat().replace('+00:00', 'Z')
        elif mode == 'future':
            data['observed_at'] = (now+timedelta(seconds=30)).isoformat().replace('+00:00', 'Z')
            data['expires_at'] = (now+timedelta(seconds=60)).isoformat().replace('+00:00', 'Z')
        elif mode == 'wrong-app':
            data['app_id'] = '5335511'
        elif mode == 'wrong-build':
            data['build_id'] = '27085256'
        elif mode == 'wrong-id':
            data['server_id'] = '76561198000000000'
        elif mode == 'not-ready':
            data['ready'] = False
        elif mode == 'timeout':
            time.sleep(15)
        body = json.dumps(data).encode()
        if mode == 'malformed':
            body = b'{bad JSON'
        elif mode in ('oversized', 'oversized-stream'):
            body += b' '*4097
        elif mode == 'html':
            media, body = 'text/html', b'<html>private fixture error</html>'
        try:
            self.send_response(code)
            self.send_header('Content-Type', media)
            self.send_header('Cache-Control', 'no-store, max-age=0')
            if mode == 'redirect':
                self.send_header('Location', 'https://untrusted.invalid/never-follow')
            if mode != 'oversized-stream':
                self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            if mode == 'slow-body':
                self.wfile.write(body[:1]); self.wfile.flush(); time.sleep(15)
                self.wfile.write(body[1:])
            else:
                self.wfile.write(body)
        except (OSError, ssl.SSLError):
            pass

server = ThreadingHTTPServer(('127.0.0.1', 443), Handler)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(a.root/'cert.pem', a.root/'key.pem')
server.socket = context.wrap_socket(server.socket, server_side=True)
(a.root/'ready.txt').write_text('ready')
server.serve_forever()
