#include "Read.h"
#include <curl/curl.h>
#include <stdio.h>
#include <string.h>

#define SET(option, value) if (curl_easy_setopt(curl, option, value) != CURLE_OK) goto done
static int success(CURL *curl) {
    long status;
    return curl_easy_perform(curl) == CURLE_OK &&
        curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &status) == CURLE_OK && status == 200;
}

static int local(const char *url, long timeout, void *context, Receiver receive) {
    CURL *curl = curl_easy_init();
    if (!curl) return 0;
    int ok = 0;
    SET(CURLOPT_PROXY, "");
    SET(CURLOPT_UNIX_SOCKET_PATH, "/tmp/verge/verge-mihomo.sock");
    SET(CURLOPT_URL, url);
    SET(CURLOPT_HTTPGET, 1L);
    SET(CURLOPT_FOLLOWLOCATION, 0L);
    SET(CURLOPT_NOSIGNAL, 1L);
    SET(CURLOPT_TIMEOUT_MS, timeout);
    SET(CURLOPT_WRITEFUNCTION, receive);
    SET(CURLOPT_WRITEDATA, context);
    ok = success(curl);
done:
    curl_easy_cleanup(curl);
    return ok;
}
#define BASE "http://localhost"
int read_connections(void *ctx, Receiver cb) { return local(BASE "/connections",1600,ctx,cb); }
#ifndef WIDGET
int read_proxies(void *ctx, Receiver cb) { return local(BASE "/proxies",1600,ctx,cb); }
int read_rules(void *ctx, Receiver cb) { return local(BASE "/rules",1600,ctx,cb); }

// Encode one segment. Reject traversal even if a router decodes before splitting.
int delay_path(const char *node, char *out, size_t size) {
    if (!node || !*node || strlen(node) > 1024 || !strcmp(node,".") || !strcmp(node,"..")) return 0;
    for (const unsigned char *p = (const unsigned char *)node; *p; ++p)
        if (*p < 32 || *p == 127 || *p == '/' || *p == '\\') return 0;
    char *escaped = curl_easy_escape(NULL, node, 0);
    if (!escaped) return 0;
    // Independent of group health checks. Only the kernel handles this URL.
    int n = snprintf(out,size,BASE "/proxies/%s/delay?timeout=5000&url=https%%3A%%2F%%2Fexample.org%%2F",escaped);
    curl_free(escaped);
    return n > 0 && (size_t)n < size;
}
int read_delay(const char *node, void *ctx, Receiver cb) {
    char url[4096];
    return delay_path(node,url,sizeof(url)) && local(url,5500,ctx,cb);
}

struct Trace {
    CURL *curl;
    void *context;
    void (*port)(void *, int);
    Receiver receive;
    size_t remaining;
};
static int progress(void *ptr, curl_off_t a, curl_off_t b, curl_off_t c, curl_off_t d) {
    struct Trace *t = ptr;
    long port = 0;
    if (t->port && curl_easy_getinfo(t->curl,CURLINFO_LOCAL_PORT,&port) == CURLE_OK && port > 0) {
        t->port(t->context,(int)port);
        t->port = NULL;
    }
    return 0;
}
static size_t body(char *data, size_t size, size_t count, void *ptr) {
    struct Trace *t = ptr;
    if (!size || count > t->remaining / size) return 0;
    t->remaining -= size * count;
    return t->receive(data,size,count,t->context);
}
int read_trace(const char *host, void *ctx, Receiver cb, void (*port)(void *, int)) {
    char url[300];
    if (!host || strlen(host)>253 || strspn(host,"abcdefghijklmnopqrstuvwxyz0123456789-.") != strlen(host)) return 0;
    snprintf(url,sizeof(url),"https://%s/cdn-cgi/trace",host);
    CURL *curl = curl_easy_init();
    if (!curl) return 0;
    int ok = 0;
    struct Trace t = {curl,ctx,port,cb,4096};
    // A fresh easy handle has no cookie engine or shared session.
    SET(CURLOPT_PROXY,"");
    SET(CURLOPT_URL,url);
    SET(CURLOPT_HTTPGET,1L);
    SET(CURLOPT_FOLLOWLOCATION,0L);
    SET(CURLOPT_NOSIGNAL,1L);
    SET(CURLOPT_TIMEOUT_MS,5000L);
    SET(CURLOPT_MAXFILESIZE_LARGE,(curl_off_t)4096);
    SET(CURLOPT_BUFFERSIZE,4096L);
    SET(CURLOPT_WRITEFUNCTION,body);
    SET(CURLOPT_WRITEDATA,&t);
    SET(CURLOPT_XFERINFOFUNCTION,progress);
    SET(CURLOPT_XFERINFODATA,&t);
    SET(CURLOPT_NOPROGRESS,0L);
    CURLcode result = curl_easy_perform(curl);
    long status = 0;
    if (result == CURLE_OK && curl_easy_getinfo(curl,CURLINFO_RESPONSE_CODE,&status) == CURLE_OK)
        ok = status == 200 ? 1 : -1;
    else if (result == CURLE_FILESIZE_EXCEEDED || result == CURLE_WRITE_ERROR)
        ok = -1;
done:
    curl_easy_cleanup(curl);
    return ok;
}
#endif

#ifndef WIDGET
// A separate wake pipe cancels even an idle transfer. The caller owns both
// ends until this worker has returned. curl strips HTTP chunk framing.
void read_rejections(int cancel_fd, void *ctx, Receiver receive) {
    CURL *curl = curl_easy_init();
    CURLM *multi = curl_multi_init();
    int added = 0, running = 1, ready = 0;
    if (!curl || !multi) goto done;
    SET(CURLOPT_PROXY, "");
    SET(CURLOPT_UNIX_SOCKET_PATH, "/tmp/verge/verge-mihomo.sock");
    SET(CURLOPT_URL, BASE "/logs?level=info");
    SET(CURLOPT_HTTPGET, 1L);
    SET(CURLOPT_FOLLOWLOCATION, 0L);
    SET(CURLOPT_NOSIGNAL, 1L);
    SET(CURLOPT_CONNECTTIMEOUT_MS, 1600L);
    SET(CURLOPT_FAILONERROR, 1L);
    SET(CURLOPT_WRITEDATA, ctx);
    SET(CURLOPT_WRITEFUNCTION, receive);
    if (curl_multi_add_handle(multi,curl) != CURLM_OK) goto done;
    added = 1;
    while (running && curl_multi_perform(multi,&running) == CURLM_OK && running) {
        long code = 0;
        curl_easy_getinfo(curl,CURLINFO_RESPONSE_CODE,&code);
        if (code && code != 200) break;
        if (code == 200 && !ready) {
            receive(NULL,0,0,ctx);
            ready = 1;
        }
        struct curl_waitfd stop = {cancel_fd,CURL_WAIT_POLLIN,0};
        if (curl_multi_wait(multi,&stop,1,60000,NULL) != CURLM_OK || stop.revents) break;
    }
done:
    if (added) curl_multi_remove_handle(multi,curl);
    if (multi) curl_multi_cleanup(multi);
    if (curl) curl_easy_cleanup(curl);
}
#endif
