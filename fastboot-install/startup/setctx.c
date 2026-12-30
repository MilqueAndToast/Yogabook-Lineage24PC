#include <sys/xattr.h>
#include <string.h>
int main(int c, char **v) { return c == 3 ? setxattr(v[1], "security.selinux", v[2], strlen(v[2]) + 1, 0) != 0 : 2; }
