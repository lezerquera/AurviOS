#pragma once
#include <QtGlobal>
namespace lab {
inline bool off(const char *key) { return qEnvironmentVariableIntValue(key)==1; }
inline bool trace() { return off("CAPSULE_VIGIA_TRACE"); }
}
