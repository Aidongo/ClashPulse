#include "Read.h"
#include <curl/curl.h>

// Deliberately no host, method, auth or path parameters.
int read_connections(void *context, size_t (*receive)(char *,size_t,size_t,void *)) {
    CURL *curl = curl_easy_init();
    if (!curl) return -1;
    int ok = 0;
#define SET(option, value) if (curl_easy_setopt(curl, option, value) != CURLE_OK) goto done
    SET(CURLOPT_PROXY, "");
    SET(CURLOPT_UNIX_SOCKET_PATH, "/tmp/verge/verge-mihomo.sock");
    SET(CURLOPT_URL, "http://localhost/connections");
    SET(CURLOPT_FOLLOWLOCATION, 0L);
    SET(CURLOPT_NOSIGNAL, 1L);
    SET(CURLOPT_TIMEOUT_MS, 1600L);
    SET(CURLOPT_WRITEFUNCTION, receive);
    SET(CURLOPT_WRITEDATA, context);
    long status;
    if (curl_easy_perform(curl) == CURLE_OK &&
        curl_easy_getinfo(curl,CURLINFO_RESPONSE_CODE,&status) == CURLE_OK &&
        status == 200) ok = 1;
done:
    curl_easy_cleanup(curl);
    return ok;
}
