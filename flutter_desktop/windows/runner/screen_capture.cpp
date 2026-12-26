#include "screen_capture.h"

#include <wincodec.h>
#include <wrl/client.h>
#include <cstring>

using Microsoft::WRL::ComPtr;

std::vector<uint8_t> CaptureMonitorAtPointer(RECT* frame) {
  POINT cursor{};
  if (!GetCursorPos(&cursor)) return {};
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  if (!GetMonitorInfoW(MonitorFromPoint(cursor, MONITOR_DEFAULTTONULL),
                       &monitor)) return {};
  const auto& rect = monitor.rcMonitor;
  const int width = rect.right - rect.left;
  const int height = rect.bottom - rect.top;
  if (width <= 0 || height <= 0 ||
      static_cast<uint64_t>(width) * height > 40000000) return {};

  BITMAPINFO info{};
  info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  info.bmiHeader.biWidth = width;
  info.bmiHeader.biHeight = height;
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  info.bmiHeader.biCompression = BI_RGB;
  HDC screen = GetDC(nullptr);
  if (!screen) return {};
  HDC memory = CreateCompatibleDC(screen);
  void* pixels = nullptr;
  HBITMAP bitmap = memory ? CreateDIBSection(screen, &info, DIB_RGB_COLORS,
                                             &pixels, nullptr, 0) : nullptr;
  std::vector<uint8_t> bytes;
  if (bitmap && pixels) {
    HGDIOBJ previous = SelectObject(memory, bitmap);
    if (previous && BitBlt(memory, 0, 0, width, height, screen, rect.left,
                           rect.top, SRCCOPY | CAPTUREBLT)) {
      GdiFlush();
      BITMAPFILEHEADER file{};
      file.bfType = 0x4d42;
      file.bfOffBits = sizeof(file) + sizeof(info.bmiHeader);
      file.bfSize = file.bfOffBits + width * height * 4;
      bytes.resize(file.bfSize);
      memcpy(bytes.data(), &file, sizeof(file));
      memcpy(bytes.data() + sizeof(file), &info.bmiHeader, sizeof(info.bmiHeader));
      memcpy(bytes.data() + file.bfOffBits, pixels, width * height * 4);
      for (size_t i = file.bfOffBits + 3; i < bytes.size(); i += 4) bytes[i] = 255;
      *frame = rect;
    }
    if (previous) SelectObject(memory, previous);
  }
  if (bitmap) DeleteObject(bitmap);
  if (memory) DeleteDC(memory);
  ReleaseDC(nullptr, screen);
  return bytes;
}

bool CopyScreenshotToClipboard(HWND owner, const std::vector<uint8_t>& png) {
  if (png.empty() || png.size() > 160000000) return false;
  ComPtr<IWICImagingFactory> factory;
  ComPtr<IWICStream> stream;
  ComPtr<IWICBitmapDecoder> decoder;
  ComPtr<IWICBitmapFrameDecode> frame;
  ComPtr<IWICFormatConverter> converter;
  UINT width = 0, height = 0;
  if (FAILED(CoCreateInstance(CLSID_WICImagingFactory, nullptr,
                               CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory))) ||
      FAILED(factory->CreateStream(&stream)) ||
      FAILED(stream->InitializeFromMemory(const_cast<BYTE*>(png.data()),
                                          static_cast<DWORD>(png.size()))) ||
      FAILED(factory->CreateDecoderFromStream(stream.Get(), nullptr,
                         WICDecodeMetadataCacheOnLoad, &decoder)) ||
      FAILED(decoder->GetFrame(0, &frame)) ||
      FAILED(frame->GetSize(&width, &height)) || !width || !height ||
      static_cast<uint64_t>(width) * height > 40000000 ||
      FAILED(factory->CreateFormatConverter(&converter)) ||
      FAILED(converter->Initialize(frame.Get(), GUID_WICPixelFormat32bppBGR,
                    WICBitmapDitherTypeNone, nullptr, 0, WICBitmapPaletteTypeCustom))) {
    return false;
  }

  const UINT pixel_count = width * height * 4;
  HGLOBAL dib = GlobalAlloc(GMEM_MOVEABLE, sizeof(BITMAPINFOHEADER) + pixel_count);
  if (!dib) return false;
  auto* header = static_cast<BITMAPINFOHEADER*>(GlobalLock(dib));
  if (!header) {
    GlobalFree(dib);
    return false;
  }
  *header = {};
  header->biSize = sizeof(BITMAPINFOHEADER);
  header->biWidth = static_cast<LONG>(width);
  header->biHeight = -static_cast<LONG>(height);
  header->biPlanes = 1;
  header->biBitCount = 32;
  header->biCompression = BI_RGB;
  const HRESULT converted = converter->CopyPixels(nullptr, width * 4, pixel_count,
                                                    reinterpret_cast<BYTE*>(header + 1));
  GlobalUnlock(dib);

  bool success = false;
  if (SUCCEEDED(converted) && OpenClipboard(owner)) {
    success = EmptyClipboard() && SetClipboardData(CF_DIB, dib);
    CloseClipboard();
  }
  if (!success) GlobalFree(dib);
  return success;
}
