"""Private Unix socket for the C reader and the process CPU benchmark."""
import json
import socket
import threading
import time
from pathlib import Path

class Fixture:
    def __init__(self, address, disconnect=False):
        self.socket = socket.socket(socket.AF_UNIX)
        self.socket.bind(address)
        self.socket.listen(1)
        self.disconnect = disconnect
        self.requests = []
        self.closed = threading.Event()
        self.thread = threading.Thread(target=self.serve, daemon=True)
        self.thread.start()

    def serve(self):
        while True:
            stream, _ = self.socket.accept()
            with stream:
                request = b''
                while b'\r\n\r\n' not in request and len(request) < 4096:
                    chunk = stream.recv(4096)
                    if not chunk:
                        return
                    request += chunk
                self.requests.append(request.split(b'\r\n')[0])
                if self.requests[-1] != b'GET /logs?level=info HTTP/1.1':
                    return
                stream.sendall(b'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n')
                try:
                    index = 0
                    while True:
                        index += 1
                        result = 'REJECT' if index % 2 else 'DIRECT'
                        payload = '[UDP] 192.0.2.10:65006(Safari) --> www.example.com:443 match Network(udp) using '+result
                        line = (json.dumps(dict(type='info',payload=payload))+'\n').encode()
                        for piece in (line[:13],line[13:]):
                            stream.sendall(b'%x\r\n'%len(piece)+piece+b'\r\n')
                        if self.disconnect:
                            if len(self.requests) == 1:
                                break
                            stream.settimeout(3)
                            if not stream.recv(1):
                                self.closed.set()
                            return
                        time.sleep(0.1)
                except (BrokenPipeError,ConnectionResetError):
                    self.closed.set()
                    return

if __name__ == '__main__':
    import ctypes as c
    import tempfile, subprocess, os
    with tempfile.TemporaryDirectory(dir='.build') as folder:
        address = folder+'/test.sock'
        lib = folder+'/test.dylib'
        source = Path('Sources/Read.c').read_text()
        assert source.count('BASE "/logs?level=info"') == 1
        source = source.replace('/tmp/verge/verge-mihomo.sock',address)
        assert '/tmp/verge/' not in source
        subprocess.run(['xcrun','clang','-O2','-dynamiclib','-ISources','-x','c','-','-lcurl','-o',lib],input=source.encode(),check=True)
        read = c.CDLL(lib).read_rejections
        fixture = Fixture(address,disconnect=True)
        r,w = os.pipe()
        data = bytearray()
        @c.CFUNCTYPE(c.c_size_t,c.c_void_p,c.c_size_t,c.c_size_t,c.c_void_p)
        def callback(p,size,n,_):
            if p:
                data.extend(c.string_at(p,size*n))
            return size*n
        read.argtypes = (c.c_int,c.c_void_p,type(callback))
        read.restype = None
        read(r,None,callback)
        assert json.loads(data)['payload'].endswith('REJECT')
        data.clear()
        worker = threading.Thread(target=read,args=(r,None,callback),daemon=True)
        worker.start()
        until = time.monotonic()+3
        while not data.endswith(b'\n') and time.monotonic() < until:
            time.sleep(0.005)
        assert data.endswith(b'\n') and len(fixture.requests) == 2
        start = time.monotonic()
        os.write(w,b'1')
        worker.join(timeout=1)
        assert not worker.is_alive() and fixture.closed.wait(1)
        print('PASS C9 C10 real curl GET private fixture, chunked response, EOF + idle cancellation ms',round((time.monotonic()-start)*1000,2))
        os.close(w)
        os.close(r)
