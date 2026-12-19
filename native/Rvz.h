#pragma once

#include <cstddef>

extern "C" bool sms_convert_rvz(const char* source, const char* destination, char* error, std::size_t error_size);
