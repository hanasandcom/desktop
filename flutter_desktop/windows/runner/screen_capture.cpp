#include "screen_capture.h"

#include <commdlg.h>
#include <algorithm>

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

namespace {
bool DecodeScreenshot(const std::vector<uint8_t>& png, BITMAPINFO* info,
                      std::vector<uint8_t>* pixels) {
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

  auto& header = info->bmiHeader;
  header.biSize = sizeof(BITMAPINFOHEADER);
  header.biWidth = static_cast<LONG>(width);
  header.biHeight = -static_cast<LONG>(height);
  header.biPlanes = 1;
  header.biBitCount = 32;
  header.biCompression = BI_RGB;
  const UINT pixel_count = width * height * 4;
  pixels->resize(pixel_count);
  return SUCCEEDED(converter->CopyPixels(nullptr, width * 4, pixel_count,
                                         pixels->data()));
}
bool PrintScreenshotBitmap(HDC printer, const BITMAPINFO* bitmap,
                           const std::vector<uint8_t>& pixels, const wchar_t* output) {
  const auto& info = *bitmap;
  const int page_width = GetDeviceCaps(printer, HORZRES);
  const int page_height = GetDeviceCaps(printer, VERTRES);
  const int dpi_x = GetDeviceCaps(printer, LOGPIXELSX);
  const int dpi_y = GetDeviceCaps(printer, LOGPIXELSY);
  const int source_width = info.bmiHeader.biWidth;
  const int source_height = -info.bmiHeader.biHeight;
  bool printed = false;
  if (page_width > 0 && page_height > 0 && dpi_x > 0 && dpi_y > 0) {
    const auto scale = std::min(static_cast<double>(page_width) / source_width / dpi_x,
                                static_cast<double>(page_height) / source_height / dpi_y);
    const int width = std::max(1, static_cast<int>(source_width * scale * dpi_x));
    const int height = std::max(1, static_cast<int>(source_height * scale * dpi_y));
    DOCINFOW document{};
    document.cbSize = sizeof(document);
    document.lpszDocName = L"Hanasand Screenshot";
    document.lpszOutput = output;
    if (StartDocW(printer, &document) > 0) {
      if (StartPage(printer) > 0) {
        SetStretchBltMode(printer, HALFTONE);
        SetBrushOrgEx(printer, 0, 0, nullptr);
        const int rows = StretchDIBits(printer, (page_width - width) / 2,
            (page_height - height) / 2, width, height, 0, 0, source_width,
            source_height, pixels.data(), &info, DIB_RGB_COLORS, SRCCOPY);
        if (rows != static_cast<int>(GDI_ERROR) && rows != 0 && EndPage(printer) > 0) {
          printed = EndDoc(printer) > 0;
        }
      }
      if (!printed) AbortDoc(printer);
    }
  }
  return printed;
}
}  // namespace

bool CopyScreenshotToClipboard(HWND owner, const std::vector<uint8_t>& png) {
  BITMAPINFO info{};
  std::vector<uint8_t> pixels;
  if (!DecodeScreenshot(png, &info, &pixels)) return false;
  HGLOBAL dib = GlobalAlloc(GMEM_MOVEABLE, sizeof(BITMAPINFOHEADER) + pixels.size());
  if (!dib) return false;
  auto* header = static_cast<BITMAPINFOHEADER*>(GlobalLock(dib));
  if (!header) {
    GlobalFree(dib);
    return false;
  }
  *header = info.bmiHeader;
  std::copy(pixels.begin(), pixels.end(), reinterpret_cast<BYTE*>(header + 1));
  GlobalUnlock(dib);

  bool success = false;
  if (OpenClipboard(owner)) {
    success = EmptyClipboard() && SetClipboardData(CF_DIB, dib);
    CloseClipboard();
  }
  if (!success) GlobalFree(dib);
  return success;
}

bool PrintScreenshot(HWND owner, const std::vector<uint8_t>& png) {
  BITMAPINFO info{};
  std::vector<uint8_t> pixels;
  if (!DecodeScreenshot(png, &info, &pixels)) return false;

  PRINTDLGW dialog{};
  dialog.lStructSize = sizeof(dialog);
  dialog.hwndOwner = owner;
  dialog.Flags = PD_RETURNDC | PD_NOSELECTION | PD_NOPAGENUMS | PD_USEDEVMODECOPIESANDCOLLATE;
  const bool accepted = PrintDlgW(&dialog) != FALSE;
  if (dialog.hDevMode) GlobalFree(dialog.hDevMode);
  if (dialog.hDevNames) GlobalFree(dialog.hDevNames);
  HDC printer = dialog.hDC;
  if (!accepted || !printer) {
    if (printer) DeleteDC(printer);
    return false;
  }

  const bool printed = PrintScreenshotBitmap(printer, &info, pixels, nullptr);
  DeleteDC(printer);
  return printed;
}

bool PrintScreenshotToPdf(HDC printer, const std::vector<uint8_t>& png,
                          const wchar_t* output) {
  BITMAPINFO info{};
  std::vector<uint8_t> pixels;
  return printer && output && *output && DecodeScreenshot(png, &info, &pixels) &&
         PrintScreenshotBitmap(printer, &info, pixels, output);
}
