import { exists } from std.fs;
import { read_file_limited } from .fs;
import { Env, ProcessError } from std.process;

import { script_read_error } from .fs;

fn read_env(key: string): ?string {
    var env = Env.load() catch (problem) { return none; };
    return env[key];
}

fn write_env(key: string, value: string): void ! ProcessError {
    var env = Env.load()!;
    env.set(key, value)!;
}

pub enum ConfigError: i32 {
    invalid_value = 0,
}

fn parse_positive_usize(raw: string): usize ! ConfigError {
    const bytes = raw.bytes();
    if bytes.len() == 0 {
        throw ConfigError.invalid_value;
    }
    var value: usize = 0;
    const max_value: usize = 18446744073709551615;
    for byte in bytes {
        if byte < 48 or byte > 57 {
            throw ConfigError.invalid_value;
        }
        const digit: usize = (byte - 48) as usize;
        if value > (max_value - digit) / 10 {
            throw ConfigError.invalid_value;
        }
        value = value * 10 + digit;
    }
    if value == 0 {
        throw ConfigError.invalid_value;
    }
    return value;
}

fn parse_bool(raw: string): bool ! ConfigError {
    if raw == "true" or raw == "yes" or raw == "1" or raw == "on" {
        return true;
    }
    if raw == "false" or raw == "no" or raw == "0" or raw == "off" {
        return false;
    }
    throw ConfigError.invalid_value;
}

pub struct RuntimeSizeSettings {
    pub stack_size: usize;
    pub gc_threshold: usize;
    pub thread_pool_size: usize;
    pub trace_records: usize;
}

fn positive_size(raw: string): usize ! ConfigError {
    var digits = raw.clone();
    if digits.starts_with("+") {
        digits = digits.slice(1, digits.len());
    }
    return parse_positive_usize(digits);
}

pub fn runtime_size_settings(): RuntimeSizeSettings ! ConfigError {
    var result = RuntimeSizeSettings {
        stack_size: 8 * 1024 * 1024,
        gc_threshold: 0,
        thread_pool_size: 0,
        trace_records: 4096
    };
    if read_env("RUNTIME_QJS_STACK_SIZE") is raw {
        result.stack_size = positive_size(raw)!;
    }
    if read_env("RUNTIME_QJS_GC_THRESHOLD") is raw {
        if raw.len() != 0 {
            result.gc_threshold = positive_size(raw)!;
        }
    }
    if read_env("RUNTIME_LIBUV_THREADPOOL_SIZE") is raw {
        if raw.len() != 0 {
            result.thread_pool_size = positive_size(raw)!;
        }
    }
    if read_env("RUNTIME_TELEMETRY_TRACE_RECORDS") is raw {
        result.trace_records = positive_size(raw)!;
    }
    return result;
}

pub fn trace_limit_exceeded(sizes: &const RuntimeSizeSettings, console_enabled: bool): bool {
    return console_enabled and sizes.trace_records > 1048576;
}

pub struct TelemetryConsoleSettings {
    pub enabled: bool;
    pub port: u16;
}

fn parse_console_enabled(raw: string): bool ! ConfigError {
    var lower: List<u8> = list<u8>();
    for byte in raw.bytes() {
        if byte >= 65 and byte <= 90 {
            lower.push(byte + 32);
        } else {
            lower.push(byte);
        }
    }
    const lower_text = string.from(lower[..]) catch (code) {
        panic("ASCII configuration key contains invalid UTF-8");
    };
    return parse_bool(lower_text);
}

fn parse_port(raw: string): u16 ! ConfigError {
    var digits = raw.clone();
    var negative = false;
    if digits.starts_with("+") {
        digits = digits.slice(1, digits.len());
    } else if digits.starts_with("-") {
        negative = true;
        digits = digits.slice(1, digits.len());
    }
    const bytes = digits.bytes();
    if bytes.len() == 0 {
        throw ConfigError.invalid_value;
    }
    var all_zero = true;
    for byte in bytes {
        if byte != 48 {
            all_zero = false;
        }
    }
    if all_zero {
        return 0;
    }
    if negative {
        throw ConfigError.invalid_value;
    }
    const value = parse_positive_usize(digits)!;
    if value > 65535 {
        throw ConfigError.invalid_value;
    }
    return value as u16;
}

pub fn telemetry_console_settings(): TelemetryConsoleSettings ! ConfigError {
    var enabled = false;
    var port: u16 = 0;
    if read_env("RUNTIME_TELEMETRY_CONSOLE") is raw_enabled {
        enabled = parse_console_enabled(raw_enabled)!;
    }
    if read_env("RUNTIME_TELEMETRY_CONSOLE_PORT") is raw_port {
        port = parse_port(raw_port)!;
    }
    return TelemetryConsoleSettings {
        enabled: enabled,
        port: port
    };
}

pub fn native_stack_trace_enabled(): bool ! ConfigError {
    if read_env("RUNTIME_NATIVE_STACK_TRACE") is raw {
        return parse_console_enabled(raw)!;
    }
    return false;
}

fn space(byte: u8): bool {
    return byte == 32 or byte == 9 or byte == 13;
}

fn comment_space(byte: u8): bool {
    return space(byte) or byte == 10 or byte == 11 or byte == 12;
}

fn trim(value: string): string {
    const bytes = value.bytes();
    var start: usize = 0;
    var end = bytes.len();
    while start < end and space(bytes[start]) {
        start = start + 1;
    }
    while end > start and space(bytes[end - 1]) {
        end = end - 1;
    }
    return value.slice(start, end);
}

fn content_before_comment(value: string): string {
    const bytes = value.bytes();
    var quote: u8 = 0;
    var escaped = false;
    var index: usize = 0;
    while index < bytes.len() {
        const byte = bytes[index];
        if escaped {
            escaped = false;
        } else if quote != 0 and byte == 92 {
            escaped = true;
        } else if quote != 0 {
            if byte == quote {
                quote = 0;
            }
        } else if byte == 34 or byte == 39 {
            quote = byte;
        } else if byte == 35 and (index == 0 or comment_space(bytes[index - 1])) {
            return trim(value.slice(0, index));
        }
        index = index + 1;
    }
    return trim(value);
}

fn load_line(raw: string): i32 {
    var line = trim(raw);
    if line.len() == 0 or line.starts_with("#") {
        return 0;
    }
    if line.starts_with("export ") {
        line = trim(line.slice(7, line.len()));
    }
    const bytes = line.bytes();
    var equals = bytes.len();
    var index: usize = 0;
    while index < bytes.len() {
        if bytes[index] == 61 {
            equals = index;
            break;
        }
        index = index + 1;
    }
    if equals == bytes.len() {
        return 0;
    }
    const key = trim(line.slice(0, equals));
    if key.len() == 0 {
        return 0;
    }
    for byte in key.bytes() {
        if byte == 0 {
            return 3;
        }
    }
    const raw_value = content_before_comment(line.slice(equals + 1, line.len()));
    const content = raw_value.bytes();
    var value = raw_value.clone();
    if content.len() >= 2 and ((content[0] == 34 and content[content.len() - 1] == 34) or
        (content[0] == 39 and content[content.len() - 1] == 39)
    ) {
        value = raw_value.slice(1, raw_value.len() - 1);
    }
    for byte in value.bytes() {
        if byte == 0 {
            return 2;
        }
    }
    if read_env(key.clone()) is existing {
        return 0;
    }
    write_env(key, value) catch (code) {
        return 1;
    };
    return 0;
}

pub fn load_dotenv(): i32 {
    var path = ".env";
    var required = false;
    if read_env("DOTENV") is configured {
        if configured.len() == 0 {
            return 0;
        }
        path = configured;
        required = true;
    }
    if not required {
        const found = exists(path.clone()) catch (code) => false;
        if not found {
            return 0;
        }
    }
    const content = read_file_limited(path, 1024 * 1024);
    if content is none {
        return dotenv_file_error(path.clone());
    }
    const bytes = content.bytes();
    var start: usize = 0;
    var index: usize = 0;
    while index <= bytes.len() {
        if index == bytes.len() or bytes[index] == 10 {
            const line_status = load_line(content.slice(start, index));
            if line_status != 0 {
                return 4 + line_status;
            }
            start = index + 1;
        }
        index = index + 1;
    }
    return 0;
}

fn dotenv_file_error(path: string): i32 {
    const reason = script_read_error(path, 1024 * 1024);
    if reason == 4 {
        return 5;
    }
    return 2 + reason as i32;
}
