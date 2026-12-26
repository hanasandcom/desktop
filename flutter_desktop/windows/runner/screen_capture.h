#pragma once

#include <windows.h>
#include <cstdint>
#include <vector>

std::vector<uint8_t> CaptureMonitorAtPointer(RECT* frame);
bool CopyScreenshotToClipboard(HWND owner, const std::vector<uint8_t>& png);
bool PrintScreenshot(HWND owner, const std::vector<uint8_t>& png);
