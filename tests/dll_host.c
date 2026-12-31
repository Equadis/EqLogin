/* Stands in for WoW.exe: loads the DLL and prints the variable it left. */
#include <stdio.h>
#include <windows.h>

int main(int argc, char **argv)
{
    char key[600] = "";
    if (argc < 2 || !LoadLibraryA(argv[1])) return 1;
    GetEnvironmentVariableA("WOW_ENCRYPTION_KEY", key, sizeof key);
    puts(key);
    return 0;
}
