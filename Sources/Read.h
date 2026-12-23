#include <stddef.h>
typedef size_t (*Receiver)(char *,size_t,size_t,void *);
int read_connections(void *, Receiver);
#ifndef WIDGET
int read_proxies(void *, Receiver);
int read_rules(void *, Receiver);
int read_delay(const char *, void *, Receiver);
int delay_path(const char *, char *, size_t);
int read_trace(const char *, void *, Receiver, void (*)(void *, int));
#endif
