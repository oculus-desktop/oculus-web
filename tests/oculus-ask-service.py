#!/usr/bin/python3 -I
"""A stand-in for the model service socket. The answer is "echo:" and the message it was sent; a message that starts
with "slow" is answered after a pause, and one that starts with "translate" with a call of the translation tool."""
import http.server, json, os, socketserver, sys, threading, time


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def address_string(self):
        return "unix"

    def log_message(self, *args):
        pass

    def send_json(self, value):
        data = json.dumps(value).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/oculus/v1/status":
            self.send_json({"enabled": True})
        elif self.path == "/v1/models":
            self.send_json({"data": [{"id": "tiny", "tools": True}]})
        elif self.path == "/oculus/v1/catalog":
            self.send_json({"models": [{"id": "tiny", "name": "Tiny", "kind": "chat", "tools": True}]})
        else:
            self.send_error(404)

    def chunk(self, data):
        self.wfile.write(b"%x\r\n" % len(data) + data + b"\r\n")
        self.wfile.flush()

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        text = body["messages"][-1]["content"]
        offered = [t["function"]["name"] for t in body.get("tools", [])]
        # A message that starts with "translate" makes the model call the translation tool, once
        call = None
        if text.startswith("translate") and "page.translate" in offered:
            call = {"index": 0, "id": "call_1",
                    "function": {"name": "page.translate", "arguments": json.dumps({"text": "<b>bonjour</b>"})}}
        try:
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            if text.startswith("slow"):
                time.sleep(1.5)
            delta = {"tool_calls": [call]} if call else {"content": "echo:" + text}
            event = {"choices": [{"delta": delta}]}
            self.chunk(("data: " + json.dumps(event) + "\n\n").encode())
            self.chunk(b"data: [DONE]\n\n")
            self.wfile.write(b"0\r\n\r\n")
        except (BrokenPipeError, ConnectionResetError):
            # The question was stopped
            self.close_connection = True


class Server(socketserver.ThreadingMixIn, socketserver.UnixStreamServer):
    daemon_threads = True


def exit_with_test():
    """The test holds the other end of standard input: when it goes, however it goes, so does this service."""
    sys.stdin.read()
    os._exit(0)


threading.Thread(target=exit_with_test, daemon=True).start()
Server(sys.argv[1], Handler).serve_forever()
