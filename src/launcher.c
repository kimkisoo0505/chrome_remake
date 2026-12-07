#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <dlfcn.h>
#include <libgen.h>
#include <limits.h>
#include <mach-o/dyld.h>

typedef int (*ChromeMainFunc)(int argc, const char **argv);

int main(int argc, const char **argv) {
    char exe_path[PATH_MAX];
    uint32_t size = sizeof(exe_path);
    if (_NSGetExecutablePath(exe_path, &size) != 0) {
        return 1;
    }
    char real_exe[PATH_MAX];
    if (!realpath(exe_path, real_exe)) {
        strncpy(real_exe, exe_path, sizeof(real_exe) - 1);
        real_exe[sizeof(real_exe) - 1] = '\0';
    }
    char exe_copy[PATH_MAX];
    strncpy(exe_copy, real_exe, sizeof(exe_copy) - 1);
    exe_copy[sizeof(exe_copy) - 1] = '\0';
    char *dir = dirname(exe_copy);

    if (!getenv("CHROME_REMAKE_LAUNCHED")) {
        char shim_path[PATH_MAX];
        snprintf(shim_path, sizeof(shim_path),
                 "%s/../Frameworks/Google Chrome Framework.framework/Versions/158.0.8127.108/Libraries/libchrome1015shim.dylib",
                 dir);
        setenv("DYLD_INSERT_LIBRARIES", shim_path, 1);
        setenv("CHROME_REMAKE_LAUNCHED", "1", 1);

        int has_udd = 0;
        for (int i = 1; i < argc; i++) {
            if (strncmp(argv[i], "--user-data-dir", 15) == 0) {
                has_udd = 1;
                break;
            }
        }

        const char **new_argv = (const char **)calloc((size_t)argc + 4, sizeof(char *));
        for (int i = 0; i < argc; i++) {
            new_argv[i] = argv[i];
        }
        int idx = argc;
        char udd_arg[PATH_MAX];
        if (!has_udd) {
            const char *home = getenv("HOME");
            if (home) {
                snprintf(udd_arg, sizeof(udd_arg), "--user-data-dir=%s/Library/Application Support/Chrome Remake", home);
                new_argv[idx++] = udd_arg;
            }
        }
        new_argv[idx++] = "--use-mock-keychain";
        new_argv[idx] = NULL;
        execv(real_exe, (char * const *)new_argv);
        return 1;
    }

    char fw_path[PATH_MAX];
    snprintf(fw_path, sizeof(fw_path),
             "%s/../Frameworks/Google Chrome Framework.framework/Versions/158.0.8127.108/Google Chrome Framework",
             dir);
    void *fw = dlopen(fw_path, RTLD_LAZY | RTLD_GLOBAL);
    if (!fw) {
        fprintf(stderr, "Failed to load framework: %s\n", dlerror());
        return 1;
    }
    ChromeMainFunc chrome_main = (ChromeMainFunc)dlsym(fw, "ChromeMain");
    if (!chrome_main) {
        fprintf(stderr, "Failed to find ChromeMain: %s\n", dlerror());
        return 1;
    }
    return chrome_main(argc, argv);
}
