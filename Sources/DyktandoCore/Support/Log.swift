import os

/// Shared loggers. View with: /usr/bin/log stream --predicate 'subsystem == "work.letdawid.dyktando"'
public enum Log {
    public static let subsystem = "work.letdawid.dyktando"

    public static let transcription = Logger(subsystem: subsystem, category: "transcription")
    public static let audio = Logger(subsystem: subsystem, category: "audio")
    public static let pipeline = Logger(subsystem: subsystem, category: "pipeline")
}
