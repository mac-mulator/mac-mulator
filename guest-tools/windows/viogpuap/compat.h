#pragma once
// MSVC only: the name of the function, as a wide string
#include <cstring>
#include <string>
#define __FUNCTIONW__ (std::wstring(__func__, __func__ + strlen(__func__)).c_str())
