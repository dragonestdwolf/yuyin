"""通过 macOS usbmuxd 将指定 iPhone 的余音请求转到本机，不开放网络端口。"""
import asyncio, plistlib, struct, socket, sys
from pathlib import Path

async def request(reader, writer, **msg):
    body = plistlib.dumps(dict(ClientVersionString="Yuyin", ProgName="Yuyin", **msg))
    writer.write(struct.pack("<4I", 16+len(body), 1, 8, 1)+body)
    size, _, _, _ = struct.unpack("<4I", await reader.readexactly(16))
    return plistlib.loads(await reader.readexactly(size-16))

async def channel(device):
    r,w = await asyncio.open_unix_connection('/var/run/usbmuxd')
    try:
        res = await request(r,w,MessageType='Connect',DeviceID=device,PortNumber=socket.htons(24450))
        if res.get('Number') != 0: return
        w.write(secret)
        if await asyncio.wait_for(r.readexactly(1), 4) != b'!': return
        first = await r.read(65536)
        if not first: return
        sr,sw = await asyncio.open_connection('127.0.0.1',4450)
        try:
            sw.write(first)
            async def pump(a,b):
                while buf := await a.read(65536):
                    b.write(buf)
                    await b.drain()
            tasks = [asyncio.create_task(pump(r,sw)),asyncio.create_task(pump(sr,w))]
            try: await asyncio.wait(tasks,return_when=asyncio.FIRST_COMPLETED)
            finally:
                for task in tasks: task.cancel()
                await asyncio.gather(*tasks,return_exceptions=True)
        finally: sw.close()
    finally: w.close()

async def main():
    pool=set()
    while True:
        device=None
        try:
            r,w=await asyncio.open_unix_connection('/var/run/usbmuxd')
            try: devices=(await request(r,w,MessageType='ListDevices'))['DeviceList']
            finally: w.close()
            device=next((d['DeviceID'] for d in devices if d['Properties']['ConnectionType']=='USB' and d['Properties']['SerialNumber']==sys.argv[1]),None)
            if device is not None:
                while len(pool)<6:
                    t=asyncio.create_task(channel(device))
                    pool.add(t)
                    def done(task):
                        pool.discard(task)
                        if not task.cancelled(): task.exception()
                    t.add_done_callback(done)
        except (OSError,asyncio.IncompleteReadError): pass
        await asyncio.sleep(1 if device is not None else 4)

if __name__=='__main__':
    secret=Path(sys.argv[2]).read_bytes()
    assert len(secret)==32
    asyncio.run(main())
