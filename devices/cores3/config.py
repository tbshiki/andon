"""Settings for the CoreS3. Only what may have to be adjusted on the real device is here."""

# The orientation of the screen (the value for M5.Lcd.setRotation). None keeps the orientation of UIFlow2.
# If the text is sideways or upside down, try 0 to 3.
ROTATION = None

# Brightness (0 to 255), for the list and while waiting for a connection.
BRIGHTNESS = 160
BRIGHTNESS_WAITING = 40

# Volume (0 to 255).
VOLUME = 64

# How many seconds after the last data to show that it is waiting for a connection. The bridge sends a heartbeat every 2 seconds.
TIMEOUT_MS = 6000

# At the bottom of the screen that waits for a connection, show numbers for troubleshooting (seconds since the start, bytes received, time to draw).
SHOW_DIAG = True
