#import "ATVCompat.h"
#import "ATVLog.h"
#import <CoreFoundation/CoreFoundation.h>

NSString *const ATVUserAgentProfileKey = @"ATVBrowserUserAgentProfile";
NSString *const ATVAdBlockEnabledKey = @"ATVBrowserAdBlockEnabled";
NSString *const ATVSearchEngineKey = @"ATVBrowserSearchEngine";

NSString *const ATVUAProfileIPad = @"ipad";
NSString *const ATVUAProfileIPhone = @"iphone";
NSString *const ATVUAProfileDesktop = @"desktop";
NSString *const ATVUAProfileModernIPad = @"modern_ipad";

NSString *const ATVSearchEngineDDGHTML = @"ddg_html";
NSString *const ATVSearchEngineDDGLite = @"ddg_lite";
NSString *const ATVSearchEngineGoogle = @"google";

static NSString *const ATVCompatHandledKey = @"ATVCompatibilityHandled";

// Never buffer more than 2 MB of HTML in memory on a 512 MB RAM Apple TV 3.
// Larger responses fall back to zero-buffer pass-through streaming.
static const NSUInteger ATVMaxHTMLRewriteBytes = 2U * 1024U * 1024U;

// 2 MB in-memory cache, 16 MB on-disk cache.
static const NSUInteger ATVMemoryCacheCapacity = 2U * 1024U * 1024U;
static const NSUInteger ATVDiskCacheCapacity = 16U * 1024U * 1024U;

// Minimal 1x1 transparent GIF returned for blocked image requests.
static const unsigned char ATVTransparentGIFBytes[] = {
    0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x01, 0x00, 0x01, 0x00, 0x80, 0x00, 0x00,
    0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0x21, 0xF9, 0x04, 0x01, 0x00, 0x00, 0x00,
    0x00, 0x2C, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x02, 0x02,
    0x44, 0x01, 0x00, 0x3B
};

static volatile uint32_t gBlockedRequestCount = 0;
static NSSet *gBlockedDomains = nil;

// Strictly ES5-compatible compatibility layer for legacy UIWebView (WebKit 600.1.4).
// Avoid let/const, arrow functions, classes, template literals, optional chaining, etc.
static NSString *const ATVCompatibilityScript =
    @"<script>(function(w,d){"
    @"if(w.__atvCompatLoaded)return;"
    @"w.__atvCompatLoaded=true;"
    @"if(!w.globalThis)w.globalThis=w;"
    @"if(!w.requestAnimationFrame){w.requestAnimationFrame=w.webkitRequestAnimationFrame||function(cb){return w.setTimeout(function(){cb(+new Date());},16);};}"
    @"if(!w.cancelAnimationFrame){w.cancelAnimationFrame=w.webkitCancelAnimationFrame||function(id){w.clearTimeout(id);};}"
    @"if(!w.queueMicrotask&&w.Promise){w.queueMicrotask=function(fn){w.Promise.resolve().then(fn);};}"
    @"if(typeof Object.assign!=='function'){"
      @"Object.assign=function(target){"
        @"if(target===null||target===undefined)throw new TypeError('Cannot convert undefined or null to object');"
        @"var to=Object(target);"
        @"for(var i=1;i<arguments.length;i++){"
          @"var src=arguments[i];"
          @"if(src!==null&&src!==undefined){"
            @"for(var k in src){if(Object.prototype.hasOwnProperty.call(src,k))to[k]=src[k];}"
          @"}"
        @"}"
        @"return to;"
      @"};"
    @"}"
    @"if(!Array.from){"
      @"Array.from=function(list,mapFn,thisArg){"
        @"var out=[],len=list&&list.length>>>0||0;"
        @"for(var i=0;i<len;i++){"
          @"var val=list[i];"
          @"out.push(mapFn?mapFn.call(thisArg,val,i):val);"
        @"}"
        @"return out;"
      @"};"
    @"}"
    @"if(!Array.prototype.includes){"
      @"Array.prototype.includes=function(v,from){"
        @"var len=this.length>>>0;if(len===0)return false;"
        @"var n=from|0;var i=Math.max(n>=0?n:len+n,0);"
        @"while(i<len){var cur=this[i];if(cur===v||(cur!==cur&&v!==v))return true;i++;}"
        @"return false;"
      @"};"
    @"}"
    @"if(!Array.prototype.find){"
      @"Array.prototype.find=function(pred,thisArg){"
        @"if(typeof pred!=='function')throw new TypeError('predicate must be a function');"
        @"var len=this.length>>>0;"
        @"for(var i=0;i<len;i++){var val=this[i];if(pred.call(thisArg,val,i,this))return val;}"
        @"return undefined;"
      @"};"
    @"}"
    @"if(!Array.prototype.findIndex){"
      @"Array.prototype.findIndex=function(pred,thisArg){"
        @"if(typeof pred!=='function')throw new TypeError('predicate must be a function');"
        @"var len=this.length>>>0;"
        @"for(var i=0;i<len;i++){if(pred.call(thisArg,this[i],i,this))return i;}"
        @"return -1;"
      @"};"
    @"}"
    @"if(!String.prototype.includes){"
      @"String.prototype.includes=function(s,pos){"
        @"return this.indexOf(s,pos||0)!==-1;"
      @"};"
    @"}"
    @"if(!String.prototype.startsWith){"
      @"String.prototype.startsWith=function(s,pos){"
        @"pos=pos>0?pos|0:0;"
        @"return this.substring(pos,pos+s.length)===s;"
      @"};"
    @"}"
    @"if(!String.prototype.endsWith){"
      @"String.prototype.endsWith=function(s,len){"
        @"var l=(len===undefined||len>this.length)?this.length:len;"
        @"return this.substring(l-s.length,l)===s;"
      @"};"
    @"}"
    @"if(!String.prototype.repeat){"
      @"String.prototype.repeat=function(n){"
        @"n=n|0;if(n<0)throw new RangeError('Invalid count');"
        @"var r='',s=String(this);for(var i=0;i<n;i++)r+=s;return r;"
      @"};"
    @"}"
    @"if(!String.prototype.trimStart){String.prototype.trimStart=function(){return this.replace(/^\\s+/,'');};}"
    @"if(!String.prototype.trimEnd){String.prototype.trimEnd=function(){return this.replace(/\\s+$/,'');};}"
    @"if(w.Element){"
      @"if(!w.Element.prototype.matches){"
        @"w.Element.prototype.matches=w.Element.prototype.webkitMatchesSelector||w.Element.prototype.msMatchesSelector||function(sel){"
          @"var ms=(this.document||this.ownerDocument).querySelectorAll(sel),i=ms.length;"
          @"while(--i>=0&&ms.item(i)!==this){}return i>-1;"
        @"};"
      @"}"
      @"if(!w.Element.prototype.closest){"
        @"w.Element.prototype.closest=function(sel){"
          @"var el=this;"
          @"while(el&&el.nodeType===1){if(el.matches(sel))return el;el=el.parentElement||el.parentNode;}"
          @"return null;"
        @"};"
      @"}"
      @"if(!w.Element.prototype.remove){"
        @"w.Element.prototype.remove=function(){if(this.parentNode)this.parentNode.removeChild(this);};"
      @"}"
    @"}"
    @"if(w.NodeList&&!w.NodeList.prototype.forEach){"
      @"w.NodeList.prototype.forEach=function(cb,thisArg){"
        @"for(var i=0;i<this.length;i++)cb.call(thisArg,this[i],i,this);"
      @"};"
    @"}"
    @"if(!w.URLSearchParams){"
      @"function SP(init){"
        @"this._p=[];"
        @"if(!init)return;"
        @"if(typeof init==='string'){"
          @"var s=init.charAt(0)==='?'?init.slice(1):init;"
          @"if(s){var a=s.split('&');for(var i=0;i<a.length;i++){if(!a[i])continue;var e=a[i].indexOf('=');"
            @"var k=e>=0?a[i].slice(0,e):a[i],v=e>=0?a[i].slice(e+1):'';"
            @"this._p.push([decodeURIComponent(k.replace(/\\+/g,' ')),decodeURIComponent(v.replace(/\\+/g,' '))]);}}"
        @"}else if(Object.prototype.toString.call(init)==='[object Array]'){"
          @"for(var j=0;j<init.length;j++)this._p.push([String(init[j][0]),String(init[j][1])]);"
        @"}else{"
          @"for(var key in init)if(Object.prototype.hasOwnProperty.call(init,key))this._p.push([key,String(init[key])]);"
        @"}"
      @"}"
      @"SP.prototype.append=function(k,v){this._p.push([String(k),String(v)]);};"
      @"SP.prototype.get=function(k){k=String(k);for(var i=0;i<this._p.length;i++)if(this._p[i][0]===k)return this._p[i][1];return null;};"
      @"SP.prototype.getAll=function(k){k=String(k);var r=[];for(var i=0;i<this._p.length;i++)if(this._p[i][0]===k)r.push(this._p[i][1]);return r;};"
      @"SP.prototype.has=function(k){return this.get(k)!==null;};"
      @"SP.prototype.set=function(k,v){k=String(k);v=String(v);var set=false,out=[];for(var i=0;i<this._p.length;i++){if(this._p[i][0]===k){if(!set){out.push([k,v]);set=true;}}else out.push(this._p[i]);}if(!set)out.push([k,v]);this._p=out;};"
      @"SP.prototype['delete']=function(k){k=String(k);var out=[];for(var i=0;i<this._p.length;i++)if(this._p[i][0]!==k)out.push(this._p[i]);this._p=out;};"
      @"SP.prototype.forEach=function(fn,ctx){for(var i=0;i<this._p.length;i++)fn.call(ctx,this._p[i][1],this._p[i][0],this);};"
      @"SP.prototype.toString=function(){var a=[];for(var i=0;i<this._p.length;i++)a.push(encodeURIComponent(this._p[i][0])+'='+encodeURIComponent(this._p[i][1]));return a.join('&');};"
      @"w.URLSearchParams=SP;"
    @"}"
    @"if(typeof w.URL!=='function'){"
      @"var BaseURL=w.URL;"
      @"function U(url,base){"
        @"var a=d.createElement('a');"
        @"if(base){"
          @"try{var b=d.createElement('a');b.href=String(base);"
            @"var raw=String(url);"
            @"if(/^[a-z][a-z0-9+.-]*:/i.test(raw))a.href=raw;"
            @"else if(raw.indexOf('//')===0)a.href=b.protocol+raw;"
            @"else if(raw.charAt(0)==='/')a.href=b.protocol+'//'+b.host+raw;"
            @"else{var p=b.pathname||'/';a.href=b.protocol+'//'+b.host+p.slice(0,p.lastIndexOf('/')+1)+raw;}"
          @"}catch(e){a.href=String(url);}"
        @"}else a.href=String(url);"
        @"this.href=a.href;"
        @"this.protocol=a.protocol||'';"
        @"this.host=a.host||'';"
        @"this.hostname=a.hostname||'';"
        @"this.port=a.port||'';"
        @"this.pathname=a.pathname&&a.pathname.charAt(0)!=='/'?'/'+a.pathname:(a.pathname||'/');"
        @"this.search=a.search||'';"
        @"this.hash=a.hash||'';"
        @"this.origin=(a.protocol&&a.host)?(a.protocol+'//'+a.host):'';"
        @"this.searchParams=new w.URLSearchParams(this.search);"
      @"}"
      @"U.prototype.toString=function(){return this.href;};"
      @"if(BaseURL&&BaseURL.createObjectURL)U.createObjectURL=function(b){return BaseURL.createObjectURL(b);};"
      @"if(BaseURL&&BaseURL.revokeObjectURL)U.revokeObjectURL=function(u){return BaseURL.revokeObjectURL(u);};"
      @"w.URL=U;"
    @"}"
    @"if(!w.AbortController){"
      @"w.AbortController=function(){"
        @"var ls=[];"
        @"this.signal={aborted:false,addEventListener:function(t,f){if(t==='abort'&&f)ls.push(f);},removeEventListener:function(t,f){for(var i=ls.length-1;i>=0;i--)if(ls[i]===f)ls.splice(i,1);}};"
        @"this.abort=function(){if(this.signal.aborted)return;this.signal.aborted=true;for(var i=0;i<ls.length;i++){try{ls[i]({type:'abort'});}catch(e){}}};"
      @"};"
    @"}"
    @"if(!w.AbortSignal){"
      @"w.AbortSignal=function(){this.aborted=false;this.addEventListener=function(){};this.removeEventListener=function(){};};"
      @"w.AbortSignal.abort=function(){var s=new w.AbortSignal();s.aborted=true;return s;};"
      @"w.AbortSignal.timeout=function(ms){var c=new w.AbortController();w.setTimeout(function(){c.abort();},ms|0);return c.signal;};"
      @"w.AbortSignal.any=function(){return new w.AbortSignal();};"
    @"}"
    @"if(!w.ResizeObserver){"
      @"w.ResizeObserver=function(){this.observe=function(){};this.unobserve=function(){};this.disconnect=function(){};};"
    @"}"
    @"if(!w.IntersectionObserver){"
      @"w.IntersectionObserver=function(){this.observe=function(){};this.unobserve=function(){};this.disconnect=function(){};this.takeRecords=function(){return [];};};"
    @"}"
    @"if(!w.navigator.sendBeacon){w.navigator.sendBeacon=function(){return true;};}"
    @"if(!w.fetch&&w.Promise){"
      @"function H(raw){this._h={};if(raw){var a=raw.split(/\\r?\\n/);for(var i=0;i<a.length;i++){var p=a[i].indexOf(':');if(p>0)this._h[a[i].slice(0,p).toLowerCase()]=a[i].slice(p+1).replace(/^\\s+|\\s+$/g,'');}}}"
      @"H.prototype.get=function(k){k=String(k).toLowerCase();return Object.prototype.hasOwnProperty.call(this._h,k)?this._h[k]:null;};"
      @"H.prototype.has=function(k){return this.get(k)!==null;};"
      @"H.prototype.set=function(k,v){this._h[String(k).toLowerCase()]=String(v);};"
      @"H.prototype.forEach=function(fn,ctx){for(var k in this._h)if(Object.prototype.hasOwnProperty.call(this._h,k))fn.call(ctx,this._h[k],k,this);};"
      @"function R(xhr,url){this.status=xhr.status===1223?204:xhr.status;this.statusText=xhr.statusText||'';this.url=xhr.responseURL||url||'';this.ok=this.status>=200&&this.status<300;this.headers=new H(xhr.getAllResponseHeaders());this._text=xhr.responseText||'';}"
      @"R.prototype.text=function(){return w.Promise.resolve(this._text);};"
      @"R.prototype.json=function(){try{return w.Promise.resolve(JSON.parse(this._text));}catch(e){return w.Promise.reject(e);}};"
      @"R.prototype.blob=function(){return w.Promise.resolve(new Blob([this._text]));};"
      @"R.prototype.clone=function(){return this;};"
      @"w.Headers=w.Headers||H;"
      @"w.Response=w.Response||R;"
      @"w.fetch=function(input,init){"
        @"init=init||{};"
        @"var url=typeof input==='string'?input:(input&&input.url?input.url:String(input));"
        @"var method=init.method||(input&&input.method)||'GET';"
        @"return new w.Promise(function(resolve,reject){"
          @"var x=new XMLHttpRequest();"
          @"x.open(method,url,true);"
          @"var headers=init.headers||(input&&input.headers)||{};"
          @"if(headers.forEach)headers.forEach(function(v,k){try{x.setRequestHeader(k,v);}catch(e){}});"
          @"else for(var k in headers)if(Object.prototype.hasOwnProperty.call(headers,k)){try{x.setRequestHeader(k,headers[k]);}catch(e){}}"
          @"if(init.credentials==='include')x.withCredentials=true;"
          @"x.onload=function(){resolve(new R(x,url));};"
          @"x.onerror=function(){reject(new TypeError('Network request failed'));};"
          @"x.ontimeout=function(){reject(new TypeError('Network request timed out'));};"
          @"if(init.signal&&init.signal.aborted){reject(new Error('Aborted'));return;}"
          @"x.send(init.body===undefined?null:init.body);"
        @"});"
      @"};"
    @"}"
    @"if(!w.__atvPopupBridge){"
      @"w.__atvPopupBridge=true;"
      @"w.open=function(url){if(url&&url!=='about:blank'){w.location.href=url;}return w;};"
      @"d.addEventListener('click',function(e){"
        @"var a=e.target;"
        @"while(a&&a!==d&&String(a.tagName).toUpperCase()!=='A')a=a.parentNode;"
        @"if(a&&a!==d&&a.target&&a.target.toLowerCase()==='_blank'&&a.href){e.preventDefault();w.location.href=a.href;}"
      @"},true);"
    @"}"
    @"})(window,document);</script>";

// Curated lightweight domain blocklist for ads, trackers, and heavy analytics scripts.
// Blocking these before download saves significant RAM and CPU on the single-core A5.
static NSSet *ATVLoadBlockedDomains(void) {
    NSMutableSet *domains = [NSMutableSet setWithArray:@[
        // Google ads / analytics / tag manager
        @"doubleclick.net",
        @"googlesyndication.com",
        @"googleadservices.com",
        @"google-analytics.com",
        @"googletagmanager.com",
        @"googletagservices.com",
        @"adservice.google.com",
        @"pagead2.googlesyndication.com",
        // Social / cross-site tracking
        @"connect.facebook.net",
        @"pixel.facebook.com",
        @"analytics.tiktok.com",
        @"ads-twitter.com",
        @"analytics.twitter.com",
        @"ads.linkedin.com",
        @"px.ads.linkedin.com",
        @"snap.licdn.com",
        @"ct.pinterest.com",
        // Ad networks & RTB
        @"adnxs.com",
        @"criteo.com",
        @"criteo.net",
        @"taboola.com",
        @"outbrain.com",
        @"pubmatic.com",
        @"rubiconproject.com",
        @"openx.net",
        @"casalemedia.com",
        @"advertising.com",
        @"adform.net",
        @"smartadserver.com",
        @"amazon-adsystem.com",
        @"media.net",
        @"moatads.com",
        @"adsafeprotected.com",
        @"quantserve.com",
        @"scorecardresearch.com",
        @"zedo.com",
        @"popads.net",
        @"popcash.net",
        @"propellerads.com",
        @"revcontent.com",
        @"mgid.com",
        @"teads.tv",
        @"33across.com",
        @"bidswitch.net",
        @"sharethrough.com",
        @"indexww.com",
        @"liadm.com",
        @"rlcdn.com",
        @"bluekai.com",
        @"krxd.net",
        @"demdex.net",
        @"mathtag.com",
        @"serving-sys.com",
        @"turn.com",
        // Telemetry / session replay / heavy error reporters
        @"hotjar.com",
        @"hotjar.io",
        @"fullstory.com",
        @"mouseflow.com",
        @"crazyegg.com",
        @"luckyorange.com",
        @"mixpanel.com",
        @"segment.io",
        @"segment.com",
        @"amplitude.com",
        @"branch.io",
        @"chartbeat.com",
        @"chartbeat.net",
        @"newrelic.com",
        @"nr-data.net",
        @"omtrdc.net",
        @"2o7.net",
        @"clarity.ms",
        @"bugsnag.com",
        @"onesignal.com",
        // Cookie consent / heavy popups that break old WebKit
        @"cookielaw.org",
        @"onetrust.com",
        @"quantcast.mgr.consensu.org",
        @"fundingchoicesmessages.google.com",
        @"cdn.iubenda.com"
    ]];

    // Optional user-supplied custom blocklist: one domain per line, '#' for comments.
    NSString *customPath = [ATVDataDir() stringByAppendingPathComponent:@"blocklist.txt"];
    NSString *contents = [NSString stringWithContentsOfFile:customPath encoding:NSUTF8StringEncoding error:NULL];
    if (contents.length) {
        NSUInteger added = 0;
        for (NSString *rawLine in [contents componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
            NSString *line = [rawLine stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]].lowercaseString;
            if (!line.length || [line hasPrefix:@"#"]) continue;
            [domains addObject:line];
            added++;
        }
        if (added) ATVLog(@"ADBLOCK: loaded %lu custom domains from %@", (unsigned long)added, customPath);
    }

    return [domains copy];
}

static BOOL ATVHostIsLocalOrIP(NSString *host) {
    if (!host.length) return YES;
    if ([host isEqualToString:@"localhost"] || [host hasSuffix:@".local"]) return YES;
    if ([host hasPrefix:@"127."] || [host hasPrefix:@"192.168."] || [host hasPrefix:@"10."]) return YES;
    if ([host isEqualToString:@"::1"]) return YES;
    return NO;
}

static BOOL ATVHostMatchesBlocklist(NSString *host) {
    if (!gBlockedDomains || !host.length) return NO;
    NSString *candidate = host.lowercaseString;
    if (ATVHostIsLocalOrIP(candidate)) return NO;

    for (;;) {
        if ([gBlockedDomains containsObject:candidate]) return YES;
        NSRange dot = [candidate rangeOfString:@"."];
        if (dot.location == NSNotFound) break;
        candidate = [candidate substringFromIndex:dot.location + 1];
        if (![candidate containsString:@"."]) break;
    }
    return NO;
}

static BOOL ATVShouldBlockRequest(NSURLRequest *request) {
    if (!ATVAdBlockIsEnabled()) return NO;
    NSURL *url = request.URL;
    if (!url || !url.host.length) return NO;

    // Never block the user's explicit top-level navigation.
    NSURL *mainDoc = request.mainDocumentURL;
    if (mainDoc && [mainDoc.absoluteString isEqualToString:url.absoluteString]) {
        return NO;
    }

    return ATVHostMatchesBlocklist(url.host);
}

static BOOL ATVRequestAcceptsHTML(NSURLRequest *request) {
    NSString *method = request.HTTPMethod.uppercaseString ?: @"GET";
    if (![method isEqualToString:@"GET"]) return NO;
    NSString *accept = [request valueForHTTPHeaderField:@"Accept"] ?: @"";
    return [accept rangeOfString:@"text/html" options:NSCaseInsensitiveSearch].location != NSNotFound;
}

static void ATVRemoveHeaderCaseInsensitive(NSMutableDictionary *headers, NSString *targetName) {
    NSString *lowerTarget = targetName.lowercaseString;
    for (id key in [headers allKeys]) {
        if ([key isKindOfClass:[NSString class]] && [((NSString *)key).lowercaseString isEqualToString:lowerTarget]) {
            [headers removeObjectForKey:key];
        }
    }
}

#pragma mark - Public settings & cache helpers

NSArray *ATVAvailableSearchEngines(void) {
    return @[ATVSearchEngineDDGHTML, ATVSearchEngineDDGLite, ATVSearchEngineGoogle];
}

NSString *ATVCurrentSearchEngine(void) {
    NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:ATVSearchEngineKey];
    if ([ATVAvailableSearchEngines() containsObject:saved]) {
        return saved;
    }
    return ATVSearchEngineDDGHTML;
}

void ATVSetSearchEngine(NSString *engine) {
    if (![ATVAvailableSearchEngines() containsObject:engine]) {
        engine = ATVSearchEngineDDGHTML;
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:engine forKey:ATVSearchEngineKey];
    [defaults synchronize];
    ATVLog(@"SEARCH: switched engine to %@", engine);
}

NSString *ATVSearchURLForQuery(NSString *query) {
    NSString *escaped = [query stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]] ?: query;
    NSString *engine = ATVCurrentSearchEngine();
    if ([engine isEqualToString:ATVSearchEngineDDGLite]) {
        return [NSString stringWithFormat:@"https://lite.duckduckgo.com/lite/?q=%@", escaped];
    }
    if ([engine isEqualToString:ATVSearchEngineGoogle]) {
        return [NSString stringWithFormat:@"https://www.google.com/search?q=%@", escaped];
    }
    return [NSString stringWithFormat:@"https://html.duckduckgo.com/html/?q=%@", escaped];
}

NSArray *ATVAvailableUserAgentProfiles(void) {
    return @[ATVUAProfileIPad, ATVUAProfileIPhone, ATVUAProfileDesktop, ATVUAProfileModernIPad];
}

NSString *ATVCurrentUserAgentProfile(void) {
    NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:ATVUserAgentProfileKey];
    if ([ATVAvailableUserAgentProfiles() containsObject:saved]) {
        return saved;
    }
    return ATVUAProfileIPad;
}

NSString *ATVUserAgentForProfile(NSString *profile) {
    if ([profile isEqualToString:ATVUAProfileIPhone]) {
        return @"Mozilla/5.0 (iPhone; CPU iPhone OS 8_4 like Mac OS X) AppleWebKit/600.1.4 (KHTML, like Gecko) Version/8.0 Mobile/12H143 Safari/600.1.4";
    }
    if ([profile isEqualToString:ATVUAProfileDesktop]) {
        return @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_10_5) AppleWebKit/600.8.9 (KHTML, like Gecko) Version/8.0.8 Safari/600.8.9";
    }
    if ([profile isEqualToString:ATVUAProfileModernIPad]) {
        return @"Mozilla/5.0 (iPad; CPU OS 15_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.6 Mobile/15E148 Safari/604.1";
    }
    // Default: iPad legacy matching the underlying WebKit engine.
    return @"Mozilla/5.0 (iPad; CPU OS 8_4 like Mac OS X) AppleWebKit/600.1.4 (KHTML, like Gecko) Version/8.0 Mobile/12H143 Safari/600.1.4";
}

NSString *ATVCurrentUserAgent(void) {
    return ATVUserAgentForProfile(ATVCurrentUserAgentProfile());
}

void ATVSetUserAgentProfile(NSString *profile) {
    if (![ATVAvailableUserAgentProfiles() containsObject:profile]) {
        profile = ATVUAProfileIPad;
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:profile forKey:ATVUserAgentProfileKey];
    [defaults setObject:ATVUserAgentForProfile(profile) forKey:@"UserAgent"];
    [defaults synchronize];
    ATVLog(@"UA: switched profile to %@", profile);
}

BOOL ATVAdBlockIsEnabled(void) {
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:ATVAdBlockEnabledKey];
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : YES;
}

void ATVSetAdBlockEnabled(BOOL enabled) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:enabled forKey:ATVAdBlockEnabledKey];
    [defaults synchronize];
    ATVLog(@"ADBLOCK: enabled=%@", enabled ? @"YES" : @"NO");
}

NSUInteger ATVAdBlockBlockedCount(void) {
    return (NSUInteger)__sync_add_and_fetch(&gBlockedRequestCount, 0);
}

void ATVAdBlockResetBlockedCount(void) {
    __sync_lock_test_and_set(&gBlockedRequestCount, 0);
}

void ATVConfigureMemoryFriendlyCache(void) {
    NSURLCache *cache = [[NSURLCache alloc] initWithMemoryCapacity:ATVMemoryCacheCapacity
                                                      diskCapacity:ATVDiskCacheCapacity
                                                          diskPath:@"ATVBrowserURLCache"];
    [NSURLCache setSharedURLCache:cache];
    ATVLog(@"CACHE: configured mem=%luMB disk=%luMB",
           (unsigned long)(ATVMemoryCacheCapacity / (1024 * 1024)),
           (unsigned long)(ATVDiskCacheCapacity / (1024 * 1024)));
}

void ATVClearBrowserCacheAndCookies(void) {
    [[NSURLCache sharedURLCache] removeAllCachedResponses];
    NSHTTPCookieStorage *cookies = [NSHTTPCookieStorage sharedHTTPCookieStorage];
    for (NSHTTPCookie *cookie in [cookies.cookies copy]) {
        [cookies deleteCookie:cookie];
    }
    __sync_lock_test_and_set(&gBlockedRequestCount, 0);
    ATVLog(@"CACHE: cleared URL cache, cookies, and adblock counter");
}

void ATVCompatibilityInit(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        [defaults registerDefaults:@{
            @"UserAgent": ATVCurrentUserAgent(),
            ATVAdBlockEnabledKey: @YES,
            ATVUserAgentProfileKey: ATVUAProfileIPad,
            ATVSearchEngineKey: ATVSearchEngineDDGHTML
        }];
        [defaults setObject:ATVCurrentUserAgent() forKey:@"UserAgent"];

        gBlockedDomains = ATVLoadBlockedDomains();
        ATVConfigureMemoryFriendlyCache();

        BOOL registered = [NSURLProtocol registerClass:[ATVCompatibilityURLProtocol class]];
        ATVLog(@"COMPAT: URLProtocol registered=%@ adblock=%@ domains=%lu ua=%@",
               registered ? @"YES" : @"NO",
               ATVAdBlockIsEnabled() ? @"YES" : @"NO",
               (unsigned long)gBlockedDomains.count,
               ATVCurrentUserAgentProfile());
    });
}

#pragma mark - Safe HTML <head> script injection

static NSRange ATVFindHeadEndRange(NSString *html) {
    // Match an actual <head> or <head ...> tag without matching <header>.
    static NSRegularExpression *regex = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        regex = [NSRegularExpression regularExpressionWithPattern:@"<head(\\s[^>]*)?>"
                                                        options:NSRegularExpressionCaseInsensitive
                                                          error:NULL];
    });
    if (!regex) return NSMakeRange(NSNotFound, 0);
    // Search only the first 16 KB to keep CPU cost tiny on the A5.
    NSUInteger searchLen = MIN(html.length, (NSUInteger)16384);
    NSTextCheckingResult *match = [regex firstMatchInString:html options:0 range:NSMakeRange(0, searchLen)];
    return match ? match.range : NSMakeRange(NSNotFound, 0);
}

NSString *ATVInjectCompatibilityScriptIntoHTML(NSString *html) {
    if (!html.length) return nil;

    NSRange headRange = ATVFindHeadEndRange(html);
    if (headRange.location != NSNotFound) {
        return [html stringByReplacingCharactersInRange:NSMakeRange(NSMaxRange(headRange), 0)
                                             withString:ATVCompatibilityScript];
    }

    // Fallback: only prepend if the document genuinely looks like HTML.
    NSUInteger probeLen = MIN(html.length, (NSUInteger)2048);
    NSString *prefix = [html substringToIndex:probeLen];
    if ([prefix rangeOfString:@"<html" options:NSCaseInsensitiveSearch].location == NSNotFound &&
        [prefix rangeOfString:@"<!doctype html" options:NSCaseInsensitiveSearch].location == NSNotFound &&
        [prefix rangeOfString:@"<body" options:NSCaseInsensitiveSearch].location == NSNotFound) {
        return nil;
    }

    return [ATVCompatibilityScript stringByAppendingString:html];
}

#pragma mark - ATVCompatibilityURLProtocol

@implementation ATVCompatibilityURLProtocol {
    NSURLConnection *_connection;
    NSURLResponse *_response;
    NSMutableData *_data;
    BOOL _shouldBufferHTML;
    BOOL _passthrough;
    BOOL _isBlocked;
}

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    if ([NSURLProtocol propertyForKey:ATVCompatHandledKey inRequest:request]) return NO;
    NSString *scheme = request.URL.scheme.lowercaseString;
    if (![scheme isEqualToString:@"http"] && ![scheme isEqualToString:@"https"]) return NO;

    if (ATVShouldBlockRequest(request)) return YES;
    return ATVRequestAcceptsHTML(request);
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

- (void)sendBlockedResponse {
    uint32_t count = __sync_add_and_fetch(&gBlockedRequestCount, 1);
    NSURL *url = self.request.URL;
    NSString *ext = url.pathExtension.lowercaseString ?: @"";
    NSString *accept = ([self.request valueForHTTPHeaderField:@"Accept"] ?: @"").lowercaseString;

    NSInteger statusCode = 204;
    NSString *mimeType = @"text/plain";
    NSData *body = [NSData data];

    if ([ext isEqualToString:@"js"] || [accept rangeOfString:@"javascript"].location != NSNotFound) {
        statusCode = 200;
        mimeType = @"application/javascript";
    } else if ([ext isEqualToString:@"css"] || [accept rangeOfString:@"text/css"].location != NSNotFound) {
        statusCode = 200;
        mimeType = @"text/css";
    } else if ([accept rangeOfString:@"image/"].location != NSNotFound ||
               [@[@"png", @"jpg", @"jpeg", @"gif", @"webp", @"svg"] containsObject:ext]) {
        statusCode = 200;
        mimeType = @"image/gif";
        body = [NSData dataWithBytes:ATVTransparentGIFBytes length:sizeof(ATVTransparentGIFBytes)];
    }

    NSDictionary *headers = @{
        @"Content-Type": mimeType,
        @"Content-Length": [NSString stringWithFormat:@"%lu", (unsigned long)body.length],
        @"Cache-Control": @"max-age=86400"
    };
    NSHTTPURLResponse *resp = [[NSHTTPURLResponse alloc] initWithURL:url
                                                          statusCode:statusCode
                                                         HTTPVersion:@"HTTP/1.1"
                                                        headerFields:headers];
    if (count <= 20 || (count % 25) == 0) {
        ATVLog(@"ADBLOCK: blocked #%lu %@", (unsigned long)count, url.host ?: url.absoluteString);
    }

    [self.client URLProtocol:self didReceiveResponse:resp cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    if (body.length) {
        [self.client URLProtocol:self didLoadData:body];
    }
    [self.client URLProtocolDidFinishLoading:self];
}

- (void)startLoading {
    if (ATVShouldBlockRequest(self.request)) {
        _isBlocked = YES;
        [self sendBlockedResponse];
        return;
    }

    NSMutableURLRequest *request = [self.request mutableCopy];
    [NSURLProtocol setProperty:@YES forKey:ATVCompatHandledKey inRequest:request];
    [request setValue:ATVCurrentUserAgent() forHTTPHeaderField:@"User-Agent"];

    _shouldBufferHTML = NO;
    _passthrough = NO;
    _data = nil;
    _connection = [[NSURLConnection alloc] initWithRequest:request delegate:self startImmediately:YES];
}

- (void)stopLoading {
    [_connection cancel];
    _connection = nil;
    _data = nil;
    _response = nil;
}

- (NSURLRequest *)connection:(NSURLConnection *)connection
             willSendRequest:(NSURLRequest *)request
            redirectResponse:(NSURLResponse *)redirectResponse {
    if (redirectResponse) {
        // Propagate redirects to UIWebView so relative URLs, cookies, and history stay accurate.
        NSMutableURLRequest *cleanRequest = [request mutableCopy];
        [NSURLProtocol removePropertyForKey:ATVCompatHandledKey inRequest:cleanRequest];
        [cleanRequest setValue:ATVCurrentUserAgent() forHTTPHeaderField:@"User-Agent"];
        [self.client URLProtocol:self wasRedirectedToRequest:cleanRequest redirectResponse:redirectResponse];
        [_connection cancel];
        _connection = nil;
        return nil;
    }
    return request;
}

- (void)switchToPassthroughWithInitialData:(NSData *)initialChunk {
    if (_passthrough) return;
    _passthrough = YES;
    _shouldBufferHTML = NO;
    [self.client URLProtocol:self didReceiveResponse:_response cacheStoragePolicy:NSURLCacheStorageAllowed];
    if (_data.length) {
        [self.client URLProtocol:self didLoadData:_data];
    }
    _data = nil;
    if (initialChunk.length) {
        [self.client URLProtocol:self didLoadData:initialChunk];
    }
}

- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response {
    _response = response;
    _data = nil;
    _passthrough = NO;

    NSString *mime = response.MIMEType.lowercaseString ?: @"";
    BOOL isHTML = [mime containsString:@"text/html"] || [mime containsString:@"application/xhtml+xml"];
    long long expected = response.expectedContentLength;
    BOOL sizeOK = (expected == NSURLResponseUnknownLength) || (expected >= 0 && (NSUInteger)expected <= ATVMaxHTMLRewriteBytes);

    if (isHTML && sizeOK) {
        _shouldBufferHTML = YES;
        _data = [NSMutableData data];
    } else {
        _shouldBufferHTML = NO;
        _passthrough = YES;
        [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageAllowed];
    }
}

- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data {
    if (_passthrough) {
        [self.client URLProtocol:self didLoadData:data];
        return;
    }
    if (_shouldBufferHTML) {
        if (_data.length + data.length > ATVMaxHTMLRewriteBytes) {
            ATVLog(@"COMPAT: HTML exceeded %lu bytes, streaming pass-through %@",
                   (unsigned long)ATVMaxHTMLRewriteBytes, self.request.URL.absoluteString);
            [self switchToPassthroughWithInitialData:data];
            return;
        }
        [_data appendData:data];
    }
}

- (void)connectionDidFinishLoading:(NSURLConnection *)connection {
    if (_passthrough) {
        [self.client URLProtocolDidFinishLoading:self];
        return;
    }

    if (_shouldBufferHTML && _data.length) {
        NSStringEncoding encoding = NSUTF8StringEncoding;
        if (_response.textEncodingName.length) {
            CFStringEncoding cfEncoding = CFStringConvertIANACharSetNameToEncoding((__bridge CFStringRef)_response.textEncodingName);
            if (cfEncoding != kCFStringEncodingInvalidId) {
                encoding = CFStringConvertEncodingToNSStringEncoding(cfEncoding);
            }
        }
        NSString *html = [[NSString alloc] initWithData:_data encoding:encoding];
        if (!html && encoding != NSUTF8StringEncoding) {
            html = [[NSString alloc] initWithData:_data encoding:NSUTF8StringEncoding];
        }
        NSString *rewritten = html ? ATVInjectCompatibilityScriptIntoHTML(html) : nil;
        if (rewritten) {
            NSData *modified = [rewritten dataUsingEncoding:NSUTF8StringEncoding];
            NSURL *url = _response.URL ?: self.request.URL;
            NSString *mime = _response.MIMEType.lowercaseString ?: @"text/html";
            NSHTTPURLResponse *http = [_response isKindOfClass:[NSHTTPURLResponse class]]
                ? (NSHTTPURLResponse *)_response
                : nil;
            NSURLResponse *outResponse = nil;
            if (http) {
                NSMutableDictionary *headers = http.allHeaderFields ? [http.allHeaderFields mutableCopy] : [NSMutableDictionary dictionary];
                ATVRemoveHeaderCaseInsensitive(headers, @"Content-Length");
                ATVRemoveHeaderCaseInsensitive(headers, @"Content-Encoding");
                ATVRemoveHeaderCaseInsensitive(headers, @"Transfer-Encoding");
                ATVRemoveHeaderCaseInsensitive(headers, @"Content-Type");
                [headers setObject:[NSString stringWithFormat:@"%@; charset=utf-8", mime] forKey:@"Content-Type"];
                [headers setObject:[NSString stringWithFormat:@"%lu", (unsigned long)modified.length] forKey:@"Content-Length"];
                outResponse = [[NSHTTPURLResponse alloc] initWithURL:url
                                                          statusCode:http.statusCode
                                                         HTTPVersion:@"HTTP/1.1"
                                                        headerFields:headers];
            } else {
                outResponse = [[NSURLResponse alloc] initWithURL:url
                                                        MIMEType:mime
                                           expectedContentLength:(NSInteger)modified.length
                                                textEncodingName:@"utf-8"];
            }
            ATVLog(@"COMPAT: injected ES5 polyfills into %@", url.absoluteString);
            [self.client URLProtocol:self didReceiveResponse:outResponse cacheStoragePolicy:NSURLCacheStorageNotAllowed];
            [self.client URLProtocol:self didLoadData:modified];
            [self.client URLProtocolDidFinishLoading:self];
            _data = nil;
            return;
        }
    }

    if (_response) {
        [self.client URLProtocol:self didReceiveResponse:_response cacheStoragePolicy:NSURLCacheStorageAllowed];
    }
    if (_data.length) {
        [self.client URLProtocol:self didLoadData:_data];
    }
    [self.client URLProtocolDidFinishLoading:self];
    _data = nil;
}

- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error {
    if (_isBlocked) return;
    ATVLog(@"COMPAT: request failed %@ error=%@", self.request.URL.absoluteString, error);
    [self.client URLProtocol:self didFailWithError:error];
}

@end
