#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSString *const ATVUserAgentProfileKey;
FOUNDATION_EXPORT NSString *const ATVAdBlockEnabledKey;
FOUNDATION_EXPORT NSString *const ATVSearchEngineKey;

/// Supported User-Agent profile identifiers.
FOUNDATION_EXPORT NSString *const ATVUAProfileIPad;
FOUNDATION_EXPORT NSString *const ATVUAProfileIPhone;
FOUNDATION_EXPORT NSString *const ATVUAProfileDesktop;
FOUNDATION_EXPORT NSString *const ATVUAProfileModernIPad;

/// Supported search engine identifiers.
FOUNDATION_EXPORT NSString *const ATVSearchEngineDDGHTML;
FOUNDATION_EXPORT NSString *const ATVSearchEngineDDGLite;
FOUNDATION_EXPORT NSString *const ATVSearchEngineGoogle;

/// Returns the ordered list of search engine identifiers.
NSArray *ATVAvailableSearchEngines(void);

/// Returns the persisted search engine identifier (defaults to DuckDuckGo HTML).
NSString *ATVCurrentSearchEngine(void);

/// Persists the selected search engine identifier.
void ATVSetSearchEngine(NSString *engine);

/// Builds a search URL for the given raw query using the active search engine.
NSString *ATVSearchURLForQuery(NSString *query);

/// Returns the ordered list of User-Agent profile identifiers.
NSArray *ATVAvailableUserAgentProfiles(void);

/// Returns the persisted User-Agent profile identifier (defaults to iPad legacy).
NSString *ATVCurrentUserAgentProfile(void);

/// Returns the HTTP User-Agent string for the given profile identifier.
NSString *ATVUserAgentForProfile(NSString *profile);

/// Returns the currently active HTTP User-Agent string.
NSString *ATVCurrentUserAgent(void);

/// Persists the selected User-Agent profile and updates NSUserDefaults.
void ATVSetUserAgentProfile(NSString *profile);

/// Returns whether the lightweight ad/tracker blocker is enabled (defaults to YES).
BOOL ATVAdBlockIsEnabled(void);

/// Persists the ad/tracker blocker toggle state.
void ATVSetAdBlockEnabled(BOOL enabled);

/// Returns the number of requests blocked during the current session.
NSUInteger ATVAdBlockBlockedCount(void);

/// Resets the blocked-request session counter.
void ATVAdBlockResetBlockedCount(void);

/// Configures tight NSURLCache limits suitable for Apple TV 3 (512 MB RAM).
void ATVConfigureMemoryFriendlyCache(void);

/// Clears cached responses and cookies to reclaim memory and storage.
void ATVClearBrowserCacheAndCookies(void);

/// Registers ATVCompatibilityURLProtocol once and prepares the blocklist.
void ATVCompatibilityInit(void);

/// Injects the ES5 polyfill & compatibility script into an HTML string.
/// Returns nil if the input does not look like an HTML document.
NSString *ATVInjectCompatibilityScriptIntoHTML(NSString *html);

@interface ATVCompatibilityURLProtocol : NSURLProtocol <NSURLConnectionDataDelegate>
@end
