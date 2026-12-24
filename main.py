from contextlib import asynccontextmanager
from pathlib import Path
import asyncio

from evdev import UInput, AbsInfo, ecodes as e
from fastapi import FastAPI, WebSocket, WebSocketDisconnect
from fastapi.responses import FileResponse
from fastapi.staticfiles import StaticFiles


# Display-Konfiguration
WIDTH = 1920
HEIGHT = 1080
MAX_FINGERS = 5

DEVICE_NAME = "Waydroid Web Touch"

BASE_DIR = Path(__file__).parent
WEB_DIR = BASE_DIR / "web"
NOVNC_DIR = Path("/usr/share/novnc")

controller = None
connection_lock = asyncio.Lock()


class TouchController:

    def __init__(self):
        capabilities = {
            e.EV_KEY: [
                e.BTN_TOUCH,
            ],
            e.EV_ABS: [
                (
                    e.ABS_MT_SLOT,
                    AbsInfo(0, 0, MAX_FINGERS - 1, 0, 0, 0),
                ),
                (
                    e.ABS_MT_TRACKING_ID,
                    AbsInfo(0, 0, 65535, 0, 0, 0),
                ),
                (
                    e.ABS_MT_POSITION_X,
                    AbsInfo(0, 0, WIDTH - 1, 0, 0, 0),
                ),
                (
                    e.ABS_MT_POSITION_Y,
                    AbsInfo(0, 0, HEIGHT - 1, 0, 0, 0),
                ),
            ],
        }

        self.ui = UInput(
            events=capabilities,
            name=DEVICE_NAME,
            vendor=0x1234,
            product=0x0001,
            input_props=[e.INPUT_PROP_DIRECT],
        )

        self.contacts = {}
        self.next_tracking_id = 1

        print(f"[Touch] Gerät erstellt: {self.ui.device.path}")
        print(f"[Touch] Auflösung: {WIDTH}x{HEIGHT}")
        print(f"[Touch] Maximale Finger: {MAX_FINGERS}")

    def coordinates(self, x, y):
        x = max(0.0, min(1.0, float(x)))
        y = max(0.0, min(1.0, float(y)))

        px = round(x * (WIDTH - 1))
        py = round(y * (HEIGHT - 1))

        return px, py

    def down(self, pointer_id, x, y):
        if pointer_id in self.contacts:
            return self.move(pointer_id, x, y)

        if len(self.contacts) >= MAX_FINGERS:
            return False

        used_slots = set(self.contacts.values())

        slot = next(
            i for i in range(MAX_FINGERS)
            if i not in used_slots
        )

        tracking_id = self.next_tracking_id
        self.next_tracking_id = (
            self.next_tracking_id % 65535
        ) + 1

        px, py = self.coordinates(x, y)

        self.ui.write(e.EV_ABS, e.ABS_MT_SLOT, slot)
        self.ui.write(
            e.EV_ABS,
            e.ABS_MT_TRACKING_ID,
            tracking_id,
        )
        self.ui.write(e.EV_ABS, e.ABS_MT_POSITION_X, px)
        self.ui.write(e.EV_ABS, e.ABS_MT_POSITION_Y, py)

        if not self.contacts:
            self.ui.write(e.EV_KEY, e.BTN_TOUCH, 1)

        self.contacts[pointer_id] = slot
        self.ui.syn()

        return True

    def move(self, pointer_id, x, y):
        if pointer_id not in self.contacts:
            return False

        slot = self.contacts[pointer_id]
        px, py = self.coordinates(x, y)

        self.ui.write(e.EV_ABS, e.ABS_MT_SLOT, slot)
        self.ui.write(e.EV_ABS, e.ABS_MT_POSITION_X, px)
        self.ui.write(e.EV_ABS, e.ABS_MT_POSITION_Y, py)
        self.ui.syn()

        return True

    def up(self, pointer_id):
        if pointer_id not in self.contacts:
            return

        slot = self.contacts.pop(pointer_id)

        self.ui.write(e.EV_ABS, e.ABS_MT_SLOT, slot)
        self.ui.write(e.EV_ABS, e.ABS_MT_TRACKING_ID, -1)

        if not self.contacts:
            self.ui.write(e.EV_KEY, e.BTN_TOUCH, 0)

        self.ui.syn()

    def release_all(self):
        for pointer_id in list(self.contacts):
            self.up(pointer_id)

    def close(self):
        self.release_all()
        self.ui.close()


@asynccontextmanager
async def lifespan(app):
    global controller

    controller = TouchController()

    try:
        yield
    finally:
        if controller:
            controller.close()
            controller = None


app = FastAPI(
    title="Waydroid Web",
    version="0.1.0",
    lifespan=lifespan,
)


app.mount(
    "/novnc",
    StaticFiles(directory=str(NOVNC_DIR)),
    name="novnc",
)


@app.get("/")
async def index():
    return FileResponse(WEB_DIR / "index.html")


@app.get("/api/status")
async def status():
    return {
        "application": "Waydroid Web",
        "version": "0.1.0",
        "touch_device": controller is not None,
        "active_fingers": (
            len(controller.contacts) if controller else 0
        ),
        "resolution": f"{WIDTH}x{HEIGHT}",
    }


@app.websocket("/ws/touch")
async def touch_socket(ws: WebSocket):
    if controller is None:
        await ws.close(code=1011)
        return

    if connection_lock.locked():
        await ws.close(code=1013)
        return

    async with connection_lock:
        await ws.accept()

        await ws.send_json({
            "status": "connected",
            "device": DEVICE_NAME,
            "max_fingers": MAX_FINGERS,
        })

        try:
            while True:
                data = await ws.receive_json()

                if not isinstance(data, dict):
                    continue

                event_type = data.get("type")
                pointer_id = str(data.get("id", ""))

                if not pointer_id or len(pointer_id) > 40:
                    continue

                if event_type in ("down", "move"):
                    x = data.get("x")
                    y = data.get("y")

                    if not isinstance(x, (int, float)):
                        continue
                    if not isinstance(y, (int, float)):
                        continue

                    if event_type == "down":
                        ok = controller.down(pointer_id, x, y)
                        if not ok:
                            await ws.send_json({
                                "status": "max_fingers_reached"
                            })

                    else:
                        controller.move(pointer_id, x, y)

                elif event_type in ("up", "cancel"):
                    controller.up(pointer_id)

        except WebSocketDisconnect:
            print("[Touch] Browser getrennt")

        finally:
            controller.release_all()
