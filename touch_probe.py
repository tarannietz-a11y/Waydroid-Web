import time
from evdev import UInput, AbsInfo, ecodes as e

WIDTH = 1920
HEIGHT = 1080

capabilities = {
    e.EV_KEY: [e.BTN_TOUCH],
    e.EV_ABS: [
        (e.ABS_MT_SLOT, AbsInfo(0, 0, 4, 0, 0, 0)),
        (e.ABS_MT_TRACKING_ID, AbsInfo(0, 0, 65535, 0, 0, 0)),
        (e.ABS_MT_POSITION_X, AbsInfo(0, 0, WIDTH - 1, 0, 0, 0)),
        (e.ABS_MT_POSITION_Y, AbsInfo(0, 0, HEIGHT - 1, 0, 0, 0)),
    ],
}

with UInput(
    events=capabilities,
    name="Waydroid Web Touch",
    input_props=[e.INPUT_PROP_DIRECT],
) as ui:

    print("Touchscreen bereit!")
    print("Befehl 'tap' sendet einen Test-Touch.")
    print("Befehl 'quit' beendet das Programm.")

    tracking_id = 1

    while True:
        command = input("> ").strip().lower()

        if command == "quit":
            break

        if command == "tap":
            ui.write(e.EV_ABS, e.ABS_MT_SLOT, 0)
            ui.write(e.EV_ABS, e.ABS_MT_TRACKING_ID, tracking_id)
            ui.write(e.EV_ABS, e.ABS_MT_POSITION_X, 960)
            ui.write(e.EV_ABS, e.ABS_MT_POSITION_Y, 540)
            ui.write(e.EV_KEY, e.BTN_TOUCH, 1)
            ui.syn()

            time.sleep(0.15)

            ui.write(e.EV_ABS, e.ABS_MT_TRACKING_ID, -1)
            ui.write(e.EV_KEY, e.BTN_TOUCH, 0)
            ui.syn()

            tracking_id += 1
            print("Touch gesendet!")
