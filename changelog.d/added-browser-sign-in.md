- `OathIDClient.signInWithBrowser(options:session:)` signs in through the authorize
  endpoint in the system browser (RFC 8252), with PKCE, `state` and `nonce`.
  `SystemWebAuthenticationSession` uses `ASWebAuthenticationSession` with a private-use
  scheme, or with a claimed `https` redirect URI from iOS 17.4. The tokens go to the same
  store and the same refresh as the tokens of a flow.
