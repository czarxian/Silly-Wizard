#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <cmath>
#include <string>
#include <vector>

namespace {
HANDLE process_handle = nullptr;
HANDLE job_handle = nullptr;
bool cancel_requested = false;
bool failure_cleanup_requested = false;
std::string last_error;
std::string attempt_path;

std::wstring from_utf8(const char* value) {
    if (!value) return {};
    int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value, -1, nullptr, 0);
    if (!count) return {};
    std::wstring result(count, L'\0');
    if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value, -1, &result[0], count)) return {};
    result.pop_back();
    return result;
}

std::wstring quote(const std::wstring& value) {
    std::wstring result = L"\"";
    size_t slashes = 0;
    for (wchar_t c : value) {
        if (c == L'\\') {
            ++slashes;
        } else {
            result.append(c == L'"' ? 2 * slashes + 1 : slashes, L'\\');
            result += c;
            slashes = 0;
        }
    }
    result.append(2 * slashes, L'\\');
    return result + L"\"";
}

std::string to_utf8(const std::wstring& value) {
    int count = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, value.c_str(), -1, nullptr, 0, nullptr, nullptr);
    if (!count) return {};
    std::string result(count, '\0');
    if (!WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, value.c_str(), -1, &result[0], count, nullptr, nullptr)) return {};
    result.pop_back();
    return result;
}

std::wstring join(const std::wstring& dir, const wchar_t* name) {
    return dir + (dir.empty() || dir.back() == L'\\' || dir.back() == L'/' ? L"" : L"\\") + name;
}

std::vector<wchar_t> clean_environment() {
    std::vector<wchar_t> result;
    LPWCH block = GetEnvironmentStringsW();
    if (!block) return result;
    for (const wchar_t* entry = block; *entry; entry += wcslen(entry) + 1) {
        if (_wcsnicmp(entry, L"NODE_", 5) == 0 || _wcsnicmp(entry, L"PATH=", 5) == 0) continue;
        result.insert(result.end(), entry, entry + wcslen(entry) + 1);
    }
    FreeEnvironmentStringsW(block);
    if (result.empty()) result.push_back(L'\0');
    result.push_back(L'\0');
    return result;
}

double fail(const char* operation, DWORD error) {
    last_error = std::string(operation) + " (Windows error " + std::to_string(error) + ")";
    return -1;
}
}

extern "C" __declspec(dllexport) const char* score_renderer_attempt_create(const char* root_utf8) {
    attempt_path.clear();
    const std::wstring root = from_utf8(root_utf8);
    if (root.empty()) {
        last_error = "Renderer workspace path is invalid UTF-8.";
        return attempt_path.c_str();
    }
    for (unsigned int index = 0; index < 100; ++index) {
        std::wstring name = L"attempt_" + std::to_wstring(GetCurrentProcessId()) + L"_"
            + std::to_wstring(GetTickCount64()) + L"_" + std::to_wstring(index);
        std::wstring path = join(root, name.c_str());
        if (CreateDirectoryW(path.c_str(), nullptr)) {
            attempt_path = to_utf8(path);
            if (attempt_path.empty()) last_error = "Cannot encode renderer attempt path.";
            else last_error.clear();
            return attempt_path.c_str();
        }
        DWORD error = GetLastError();
        if (error != ERROR_ALREADY_EXISTS) {
            fail("Cannot create renderer attempt", error);
            return attempt_path.c_str();
        }
    }
    last_error = "Cannot allocate a unique renderer attempt.";
    return attempt_path.c_str();
}

extern "C" __declspec(dllexport) double score_renderer_start(const char* bundle_utf8, const char* attempt_utf8, double width) {
    if (process_handle || job_handle) {
        last_error = "A renderer job is already active.";
        return -1;
    }
    const std::wstring bundle = from_utf8(bundle_utf8);
    const std::wstring attempt = from_utf8(attempt_utf8);
    if (bundle.empty() || attempt.empty() || !std::isfinite(width)
        || width < 1 || width > 10000 || width != static_cast<int>(width)) {
        last_error = "Renderer paths or image width are invalid.";
        return -1;
    }
    const std::wstring node = join(bundle, L"node.exe");
    const std::wstring script = join(bundle, L"abc_to_png.js");
    const std::wstring input = join(attempt, L"prepared.abc");
    const std::wstring settings = join(attempt, L"settings.json");
    const std::wstring log_path = join(attempt, L"render.log");

    HANDLE job = CreateJobObjectW(nullptr, nullptr);
    if (!job) return fail("Cannot create renderer job", GetLastError());
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = {};
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits, sizeof(limits))) {
        DWORD error = GetLastError();
        CloseHandle(job);
        return fail("Cannot configure renderer job", error);
    }

    SECURITY_ATTRIBUTES security = { sizeof(security), nullptr, TRUE };
    HANDLE log = CreateFileW(log_path.c_str(), GENERIC_WRITE, FILE_SHARE_READ, &security,
                             CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (log == INVALID_HANDLE_VALUE) {
        DWORD error = GetLastError();
        CloseHandle(job);
        return fail("Cannot create renderer log", error);
    }
    HANDLE null_input = CreateFileW(L"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, &security,
                                    OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (null_input == INVALID_HANDLE_VALUE) {
        DWORD error = GetLastError();
        CloseHandle(log);
        CloseHandle(job);
        return fail("Cannot open renderer input", error);
    }

    SIZE_T size = 0;
    InitializeProcThreadAttributeList(nullptr, 2, 0, &size);
    std::vector<unsigned char> storage(size);
    auto attributes = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(storage.data());
    if (!InitializeProcThreadAttributeList(attributes, 2, 0, &size)) {
        DWORD error = GetLastError();
        CloseHandle(null_input);
        CloseHandle(log);
        CloseHandle(job);
        return fail("Cannot initialize process attributes", error);
    }
    HANDLE handles[] = { log, null_input };
    if (!UpdateProcThreadAttribute(attributes, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST,
                                   handles, sizeof(handles), nullptr, nullptr)) {
        DWORD error = GetLastError();
        DeleteProcThreadAttributeList(attributes);
        CloseHandle(null_input);
        CloseHandle(log);
        CloseHandle(job);
        return fail("Cannot configure renderer handles", error);
    }
    if (!UpdateProcThreadAttribute(attributes, 0, PROC_THREAD_ATTRIBUTE_JOB_LIST,
                                   &job, sizeof(job), nullptr, nullptr)) {
        DWORD error = GetLastError();
        DeleteProcThreadAttributeList(attributes);
        CloseHandle(null_input);
        CloseHandle(log);
        CloseHandle(job);
        return fail("Cannot configure renderer containment", error);
    }

    STARTUPINFOEXW startup = {};
    startup.StartupInfo.cb = sizeof(startup);
    startup.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
    startup.StartupInfo.hStdInput = null_input;
    startup.StartupInfo.hStdOutput = log;
    startup.StartupInfo.hStdError = log;
    startup.lpAttributeList = attributes;
    PROCESS_INFORMATION process = {};
    std::wstring command = quote(node) + L" " + quote(script) + L" " + quote(input)
        + L" " + quote(attempt) + L" " + std::to_wstring(static_cast<int>(width)) + L" " + quote(settings);
    std::vector<wchar_t> environment = clean_environment();
    if (environment.empty()) {
        DWORD error = GetLastError();
        DeleteProcThreadAttributeList(attributes);
        CloseHandle(null_input);
        CloseHandle(log);
        CloseHandle(job);
        return fail("Cannot read environment", error);
    }
    BOOL started = CreateProcessW(node.c_str(), &command[0], nullptr, nullptr, TRUE,
        CREATE_NO_WINDOW | CREATE_UNICODE_ENVIRONMENT | EXTENDED_STARTUPINFO_PRESENT,
        environment.data(), bundle.c_str(), &startup.StartupInfo, &process);
    DWORD error = started ? ERROR_SUCCESS : GetLastError();
    DeleteProcThreadAttributeList(attributes);
    CloseHandle(null_input);
    CloseHandle(log);
    if (!started) {
        CloseHandle(job);
        return fail("Cannot start packaged renderer", error);
    }
    CloseHandle(process.hThread);
    process_handle = process.hProcess;
    job_handle = job;
    cancel_requested = false;
    failure_cleanup_requested = false;
    last_error.clear();
    return 0;
}

extern "C" __declspec(dllexport) double score_renderer_poll() {
    if (!process_handle || !job_handle) {
        last_error = "No renderer job is active.";
        return -2;
    }
    DWORD wait = WaitForSingleObject(process_handle, 0);
    if (wait == WAIT_TIMEOUT) return -1;
    DWORD exit_code = 0;
    if (wait != WAIT_OBJECT_0 || !GetExitCodeProcess(process_handle, &exit_code)) {
        DWORD error = GetLastError();
        fail("Cannot query renderer process", error);
        return -2;
    }
    JOBOBJECT_BASIC_ACCOUNTING_INFORMATION accounting = {};
    if (!QueryInformationJobObject(job_handle, JobObjectBasicAccountingInformation,
                                   &accounting, sizeof(accounting), nullptr)) {
        fail("Cannot query renderer job", GetLastError());
        return -2;
    }
    if (accounting.ActiveProcesses != 0) {
        if (exit_code != 0 && !cancel_requested && !failure_cleanup_requested) {
            if (!TerminateJobObject(job_handle, 1)) {
                fail("Cannot stop descendants after renderer failure", GetLastError());
                return -2;
            }
            failure_cleanup_requested = true;
        }
        return -1;
    }
    CloseHandle(process_handle);
    process_handle = nullptr;
    CloseHandle(job_handle);
    job_handle = nullptr;
    bool cancelled = cancel_requested;
    cancel_requested = false;
    failure_cleanup_requested = false;
    last_error.clear();
    return cancelled ? -3 : static_cast<double>(exit_code);
}

extern "C" __declspec(dllexport) double score_renderer_cancel() {
    if (!job_handle || !process_handle) {
        last_error = "No renderer job is active.";
        return -1;
    }
    if (!cancel_requested && !TerminateJobObject(job_handle, 1)) {
        return fail("Cannot cancel renderer job", GetLastError());
    }
    cancel_requested = true;
    last_error.clear();
    return 0;
}

extern "C" __declspec(dllexport) const char* score_renderer_error() {
    return last_error.c_str();
}
