#include "screen_capture.h"

#include <filesystem>
#include <fstream>
#include <iostream>
#include <iterator>

int wmain(int argc, wchar_t** argv) {
  if (argc != 3) return 1;
  const HRESULT initialized = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  if (FAILED(initialized)) return 2;

  std::ifstream input{std::filesystem::path(argv[1]), std::ios::binary};
  const std::vector<uint8_t> png((std::istreambuf_iterator<char>(input)),
                                 std::istreambuf_iterator<char>());
  // Select only the virtual PDF printer. This probe never uses a physical device.
  HDC printer = CreateDCW(L"WINSPOOL", L"Microsoft Print to PDF", nullptr, nullptr);
  const bool printed = printer && PrintScreenshotToPdf(printer, png, argv[2]);
  if (printer) DeleteDC(printer);
  CoUninitialize();
  if (!printed) {
    std::cerr << "Microsoft Print to PDF could not write the synthetic screenshot.\n";
    return 3;
  }
  return 0;
}
