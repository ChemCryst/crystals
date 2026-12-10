#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif

int main(int argc, char **argv)
{
    char executable_path[PATH_MAX];
#ifdef __APPLE__
    uint32_t path_size = sizeof(executable_path);
    if (_NSGetExecutablePath(executable_path, &path_size) != 0) {
        fprintf(stderr, "Unable to determine CRYSTALS executable path.\n");
        return 1;
    }
#else
    if (realpath(argv[0], executable_path) == NULL) {
        perror("Unable to determine CRYSTALS executable path");
        return 1;
    }
#endif

    char resolved_path[PATH_MAX];
    if (realpath(executable_path, resolved_path) == NULL) {
        perror("Unable to resolve CRYSTALS launcher path");
        return 1;
    }

    char *separator = strrchr(resolved_path, '/');
    if (separator == NULL) {
        fprintf(stderr, "Invalid CRYSTALS launcher path: %s\n", resolved_path);
        return 1;
    }
    *separator = '\0';

    char crystals_path[PATH_MAX];
    int path_length = snprintf(crystals_path, sizeof(crystals_path), "%s/crystals-bin", resolved_path);
    if (path_length < 0 || (size_t)path_length >= sizeof(crystals_path)) {
        fprintf(stderr, "CRYSTALS executable path is too long.\n");
        return 1;
    }

    int add_browse_argument = argc == 1;
    size_t launch_argc = (size_t)argc + (add_browse_argument ? 1U : 0U);
    char **arguments = calloc(launch_argc + 1U, sizeof(*arguments));
    if (arguments == NULL) {
        perror("Unable to allocate CRYSTALS launch arguments");
        return 1;
    }
    arguments[0] = crystals_path;
    for (int i = 1; i < argc; ++i) {
        arguments[i] = argv[i];
    }
    if (add_browse_argument) {
        arguments[argc] = "/browse";
    }
    arguments[launch_argc] = NULL;

    execv(crystals_path, arguments);
    perror("Unable to launch CRYSTALS");
    free(arguments);
    return 1;
}
