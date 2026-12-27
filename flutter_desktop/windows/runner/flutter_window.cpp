#include "flutter_window.h"
#include "screen_capture.h"

#include <flutter/standard_method_codec.h>
#include <shobjidl.h>
#include <wrl/client.h>

namespace {
constexpr int kCaptureHotkey = 0x524;
bool RecyclePhoto(HWND owner, const std::string& path) {
  if (path.empty() || path.size() > 32767 ||
      path.find('\0') != std::string::npos) return false;
  const int length = static_cast<int>(path.size());
  std::wstring wide(path.size(), L'\0');
  int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path.data(),
                                  length, wide.data(), length);
  if (count < 4) return false;
  wide.resize(count);
  if (wide.substr(1, 2) != L":\\" || wide.find(L':', 2) != std::wstring::npos ||
      GetDriveTypeW(wide.substr(0, 3).c_str()) != DRIVE_FIXED) return false;
  DWORD attrs = GetFileAttributesW(wide.c_str());
  if (attrs == INVALID_FILE_ATTRIBUTES ||
      (attrs & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT))) {
    return false;
  }

  Microsoft::WRL::ComPtr<IShellItem> item;
  Microsoft::WRL::ComPtr<IFileOperation> operation;
  BOOL cancelled = TRUE;
  return SUCCEEDED(SHCreateItemFromParsingName(wide.c_str(), nullptr,
                                              IID_PPV_ARGS(&item))) &&
         SUCCEEDED(CoCreateInstance(CLSID_FileOperation, nullptr,
                                    CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&operation))) &&
         SUCCEEDED(operation->SetOwnerWindow(owner)) &&
         SUCCEEDED(operation->SetOperationFlags(FOFX_RECYCLEONDELETE |
                     FOF_ALLOWUNDO | FOF_WANTNUKEWARNING | FOF_SILENT)) &&
         SUCCEEDED(operation->DeleteItem(item.Get(), nullptr)) &&
         SUCCEEDED(operation->PerformOperations()) &&
         SUCCEEDED(operation->GetAnyOperationsAborted(&cancelled)) && !cancelled &&
         GetFileAttributesW(wide.c_str()) == INVALID_FILE_ATTRIBUTES &&
         GetLastError() == ERROR_FILE_NOT_FOUND;
}
}  // namespace


#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  photo_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "com.hanasand.desktop/photo-review",
      &flutter::StandardMethodCodec::GetInstance());
  photo_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() != "recycle") {
      result->NotImplemented();
      return;
    }
    const auto* path = std::get_if<std::string>(call.arguments());
    result->Success(flutter::EncodableValue(path && RecyclePhoto(GetHandle(), *path)));
  });
  window_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "com.hanasand.desktop/window",
      &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    HWND window = GetHandle();
    const auto& method = call.method_name();
    if (method == "isMaximized") {
      result->Success(flutter::EncodableValue(IsZoomed(window) != FALSE));
    } else if (method == "minimize") {
      ShowWindow(window, SW_MINIMIZE);
      result->Success();
    } else if (method == "toggleMaximize") {
      ShowWindow(window, IsZoomed(window) ? SW_RESTORE : SW_MAXIMIZE);
      result->Success(flutter::EncodableValue(IsZoomed(window) != FALSE));
    } else if (method == "close") {
      PostMessageW(window, WM_CLOSE, 0, 0);
      result->Success();
    } else if (method == "startDrag") {
      ReleaseCapture();
      SendMessageW(window, WM_NCLBUTTONDOWN, HTCAPTION, 0);
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
  capture_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "com.hanasand.desktop/capture",
      &flutter::StandardMethodCodec::GetInstance());
  capture_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& method = call.method_name();
    HWND window = GetHandle();
    if (method == "captureScreen") {
      auto bytes = CaptureMonitorAtPointer(&capture_frame_);
      if (bytes.empty()) {
        result->Error("capture_failed", "Could not capture this display.");
      } else {
        result->Success(flutter::EncodableValue(std::move(bytes)));
      }
    } else if (method == "copyPng") {
      const auto* bytes = std::get_if<std::vector<uint8_t>>(call.arguments());
      result->Success(flutter::EncodableValue(
          bytes && CopyScreenshotToClipboard(window, *bytes)));
    } else if (method == "printPng") {
      const auto* bytes = call.arguments()
          ? std::get_if<std::vector<uint8_t>>(call.arguments()) : nullptr;
      result->Success(flutter::EncodableValue(bytes && PrintScreenshot(window, *bytes)));
    } else if (method == "enterCaptureOverlay") {
      previous_placement_.length = sizeof(WINDOWPLACEMENT);
      if (!capture_overlay_ && GetWindowPlacement(window, &previous_placement_)) {
        previous_style_ = GetWindowLongPtrW(window, GWL_STYLE);
        capture_overlay_ = true;
        ShowWindow(window, SW_RESTORE);
        SetWindowLongPtrW(window, GWL_STYLE, (previous_style_ & ~WS_OVERLAPPEDWINDOW) | WS_POPUP);
        SetWindowPos(window, HWND_TOPMOST, capture_frame_.left, capture_frame_.top,
                     capture_frame_.right - capture_frame_.left,
                     capture_frame_.bottom - capture_frame_.top,
                     SWP_FRAMECHANGED | SWP_SHOWWINDOW);
        SetForegroundWindow(window);
      }
      if (capture_overlay_ && window_channel_) {
        window_channel_->InvokeMethod(
            "captureOverlayChanged",
            std::make_unique<flutter::EncodableValue>(true));
      }
      result->Success(flutter::EncodableValue(capture_overlay_));
    } else if (method == "exitCaptureOverlay") {
      if (capture_overlay_) {
        capture_overlay_ = false;
        SetWindowLongPtrW(window, GWL_STYLE, previous_style_);
        SetWindowPlacement(window, &previous_placement_);
        SetWindowPos(window, HWND_NOTOPMOST, 0, 0, 0, 0,
                     SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE | SWP_FRAMECHANGED);
      }
      if (window_channel_) {
        window_channel_->InvokeMethod(
            "captureOverlayChanged",
            std::make_unique<flutter::EncodableValue>(false));
      }
      result->Success(flutter::EncodableValue(true));
    } else {
      result->NotImplemented();
    }
  });
  capture_hotkey_ = RegisterHotKey(GetHandle(), kCaptureHotkey,
                                    MOD_CONTROL | MOD_SHIFT | MOD_NOREPEAT, 'S');
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    if (capture_hotkey_) UnregisterHotKey(GetHandle(), kCaptureHotkey);
    capture_channel_.reset();
    window_channel_.reset();
    photo_channel_.reset();
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Keep the frameless resize edges in native hit-testing before Flutter's
  // child view handles client input.
  if ((message == WM_NCCALCSIZE && wparam) || message == WM_NCHITTEST) {
    return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
  }
  if (message == WM_HOTKEY && wparam == kCaptureHotkey && capture_channel_) {
    capture_channel_->InvokeMethod("globalCaptureRequested", nullptr);
    return 0;
  }
  if (message == WM_SIZE && window_channel_) {
    flutter::EncodableMap state;
    state[flutter::EncodableValue("maximized")] =
        flutter::EncodableValue(IsZoomed(hwnd) != FALSE);
    window_channel_->InvokeMethod(
        "windowStateChanged", std::make_unique<flutter::EncodableValue>(state));
  }
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
