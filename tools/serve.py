# SPDX-License-Identifier: GPL-3.0-or-later
"""Serve a built AirCombat client on loopback, without exposing the source tree."""
from argparse import ArgumentParser
from functools import partial
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from pathlib import Path


class ClientFiles(SimpleHTTPRequestHandler):
    extensions_map = dict(SimpleHTTPRequestHandler.extensions_map,
                          **{".mjs":"text/javascript",".wasm":"application/wasm",
                             ".svg":"image/svg+xml",".acd":"application/octet-stream"})

    def end_headers(self):
        self.send_header("Cache-Control","no-store")
        self.send_header("X-Content-Type-Options","nosniff")
        self.send_header("X-Frame-Options","DENY")
        super().end_headers()

    def list_directory(self,path):
        return self.send_error(404)


if __name__=="__main__":
    cli=ArgumentParser(description=__doc__)
    cli.add_argument("--port",default=8780,type=int)
    cli.add_argument("--dir",default=Path(__file__).resolve().parents[1]/"dist",type=Path)
    args=cli.parse_args()
    if not (args.dir/"index.html").is_file():cli.error("Run npm run bundle first")
    with ThreadingHTTPServer(("127.0.0.1",args.port),partial(ClientFiles,directory=args.dir)) as http:
        print(f"http://127.0.0.1:{http.server_port}/",flush=True)
        try:http.serve_forever()
        except KeyboardInterrupt:pass
