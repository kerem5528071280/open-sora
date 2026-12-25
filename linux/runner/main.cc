#include "my_application.h"

#include <cstdlib>
#include <cstring>
#include <string>
#include <unistd.h>

namespace {

// Flutter's Linux engine library exports its own `_Unwind_RaiseException`,
// which takes precedence over libgcc_s in the global symbol scope. LuaJIT
// (used by libmpv for its built-in Lua scripts) calls that symbol to unwind
// its own exceptions and crashes with SIGSEGV inside LuaJIT as soon as
// playback starts. Preloading the real libgcc_s unwinder first avoids the
// crash; re-exec with LD_PRELOAD set before GTK/Flutter are initialized.
void ensure_gcc_unwind_first(char** argv) {
  const char* preload = std::getenv("LD_PRELOAD");
  if (preload != nullptr && std::strstr(preload, "libgcc_s") != nullptr) {
    return;
  }
  if (std::getenv("OPENSORA_UNWIND_PRELOADED") != nullptr) {
    return;
  }

  std::string value = "libgcc_s.so.1";
  if (preload != nullptr && preload[0] != '\0') {
    value += ":";
    value += preload;
  }
  setenv("LD_PRELOAD", value.c_str(), 1);
  setenv("OPENSORA_UNWIND_PRELOADED", "1", 1);
  execv("/proc/self/exe", argv);
  // Re-exec failed: keep going without the workaround.
  unsetenv("OPENSORA_UNWIND_PRELOADED");
}

}  // namespace

int main(int argc, char** argv) {
  (void)argc;
  ensure_gcc_unwind_first(argv);
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
