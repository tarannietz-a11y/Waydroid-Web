from evdev import UInput, AbsInfo, ecodes as e

WIDTH = 1920
HEIGHT = 1080
MAX_FINGERS = 5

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

touchscreen = UInput(
    events=capabilities,
    name="Waydroid Web Touch",
    vendor=0x1234,
    product=0x0001,
    input_props=[e.INPUT_PROP_DIRECT],
    phys="waydroid-web/touch",
)

print("Virtueller Touchscreen erstellt!")
print(f"Name: {touchscreen.device.name}")
print(f"Pfad: {touchscreen.device.path}")
print(f"Auflösung: {WIDTH}x{HEIGHT}")
print(f"Finger: {MAX_FINGERS}")
print()
print("Gerät bleibt aktiv. Zum Beenden STRG+C drücken.")

try:
    input()
except KeyboardInterrupt:
    pass
finally:
    touchscreen.close()
    print("Touchscreen geschlossen.")
