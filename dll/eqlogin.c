/* EqLogin.dll: gives the game the key Nampower encrypts saved passwords with.
 *
 * Nampower reads WOW_ENCRYPTION_KEY from the game's environment. This sets it
 * from <game>\CustomData\EqLoginKey.txt, so no launcher has to. The first run
 * writes that file: from the player's own variable when there is one, else at
 * random. After that the file wins, so every launcher gives the same key.
 *
 * The key is not the protection by itself. Windows data protection ties each
 * saved password to the player's Windows account.
 */
#include <windows.h>

#define VARIABLE "WOW_ENCRYPTION_KEY"
#define KEY_MAX 512

/* advapi32's RtlGenRandom */
BOOLEAN WINAPI SystemFunction036(PVOID buffer, ULONG length);

static BOOL key_path(char *path)
{
    DWORD n = GetModuleFileNameA(NULL, path, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return FALSE;
    while (n > 0 && path[n - 1] != '\\') n--;
    if (n + sizeof("CustomData\\EqLoginKey.txt") > MAX_PATH) return FALSE;
    lstrcpyA(path + n, "CustomData");
    CreateDirectoryA(path, NULL);
    lstrcatA(path, "\\EqLoginKey.txt");
    return TRUE;
}

/* The first line of the file; FALSE when there is no usable one. */
static BOOL read_key(const char *path, char *key)
{
    DWORD got = 0, i;
    HANDLE f = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ, NULL,
                           OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (f == INVALID_HANDLE_VALUE) return FALSE;
    if (!ReadFile(f, key, KEY_MAX - 1, &got, NULL)) got = 0;
    CloseHandle(f);
    for (i = 0; i < got && key[i] != '\r' && key[i] != '\n'; i++) {}
    key[i] = '\0';
    return i > 0;
}

static void make_key(char *key)
{
    static const char hex[] = "0123456789abcdef";
    unsigned char raw[32];
    int i;
    DWORD n = GetEnvironmentVariableA(VARIABLE, key, KEY_MAX);
    if (n > 0 && n < KEY_MAX) return;
    key[0] = '\0';
    if (!SystemFunction036(raw, sizeof raw)) return;
    for (i = 0; i < 32; i++) {
        key[i * 2] = hex[raw[i] >> 4];
        key[i * 2 + 1] = hex[raw[i] & 15];
    }
    key[64] = '\0';
}

static void set_key(void)
{
    char path[MAX_PATH], key[KEY_MAX];
    DWORD wrote;
    HANDLE f;
    if (!key_path(path)) return;
    if (!read_key(path, key)) {
        make_key(key);
        if (!key[0]) return;
        /* CREATE_NEW: a second client starting now reads the winner's key.
           An unusable file is left alone rather than overwritten. */
        f = CreateFileA(path, GENERIC_WRITE, 0, NULL, CREATE_NEW,
                        FILE_ATTRIBUTE_NORMAL, NULL);
        if (f == INVALID_HANDLE_VALUE) {
            if (!read_key(path, key)) return;
        } else {
            BOOL ok = WriteFile(f, key, lstrlenA(key), &wrote, NULL);
            CloseHandle(f);
            if (!ok) {
                DeleteFileA(path);
                return;     /* a key that is not kept would orphan passwords */
            }
        }
    }
    SetEnvironmentVariableA(VARIABLE, key);
}

BOOL WINAPI DllMain(HINSTANCE instance, DWORD reason, LPVOID reserved)
{
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(instance);
        set_key();
    }
    return TRUE;
}
