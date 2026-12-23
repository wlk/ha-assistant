import os

/// Messages for Console.app. Never pass the access token, nor anything typed without marking it private.
public enum Log {
    public static let app = Logger(subsystem: "io.github.wlk.ha-assistant", category: "app")
}
