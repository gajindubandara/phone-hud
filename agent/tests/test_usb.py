import asyncio

from hud.usb import parse_devices, read_frame


def test_frames_with_windows_line_ends_stay_in_step():
    # adb on Windows: the length counts "\n", the bytes carry "\r\n" (seen with adb 37.0.3).
    async def run() -> list[dict[str, str]]:
        r = asyncio.StreamReader()
        r.feed_data(b"0018DKJ9X18402G11428\tdevice\r\n"
                    b"001eDKJ9X18402G11428\tunauthorized\r\n0000"
                    b"002demulator-5554\tdevice\r\nDKJ9X18402G11428\tdevice\r\n")
        r.feed_eof()
        out = []
        for _ in range(4):
            size = int(await r.readexactly(4), 16)
            out.append(parse_devices((await read_frame(r, size)).decode()))
        return out

    lists = asyncio.run(run())
    assert lists[0] == {"DKJ9X18402G11428": "device"}
    assert lists[1] == {"DKJ9X18402G11428": "unauthorized"}
    assert lists[2] == {}
    assert lists[3] == {"emulator-5554": "device", "DKJ9X18402G11428": "device"}


def test_frames_without_carriage_returns_still_work():
    async def run() -> bytes:
        r = asyncio.StreamReader()
        r.feed_data(b"abc\tdevice\n")
        r.feed_eof()
        return await read_frame(r, 11)

    assert asyncio.run(run()) == b"abc\tdevice\n"
