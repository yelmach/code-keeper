# HTTPS: Authenticated and Encrypted HTTP

Previous: [Networking](NETWORKING.md) · [Learning path](DEVOPS_FOUNDATIONS.md) · Next: [GitLab Runner](GITLAB_RUNNER.md)

## Mental model and terminology

HTTPS is HTTP exchanged through Transport Layer Security. HTTP defines requests, responses, headers, methods, status codes, and message bodies. TLS creates an authenticated, confidential, integrity-protected channel for those HTTP bytes.

TLS aims to provide:

| Property | Meaning |
|---|---|
| Confidentiality | Observers cannot read protected application data. |
| Integrity | Unauthorized modification is detected. |
| Peer authentication | A client can verify that the server controls a private key certified for the requested identity. |

HTTPS does not prove that a website is honest, secure its database at rest, or authorize a user. A malicious site can have a valid certificate for its own domain.

## Protocol position and data flow

For HTTP/1.1 or HTTP/2 over TLS, the simplified stack is:

```text
HTTP         requests, responses, cookies, application semantics
TLS          negotiation, authentication, encryption, integrity
TCP          reliable ordered byte stream
IP and link  routing and hop-by-hop delivery
```

HTTP/3 uses QUIC over UDP and integrates TLS 1.3 into QUIC. The identity and key-establishment principles remain related, but its transport mechanics differ.

```mermaid
flowchart LR
    B[Browser or API client] -->|DNS lookup| D[Destination address]
    D -->|TCP connection to 443| N[Web server or proxy]
    B <-->|TLS handshake| N
    B <-->|Encrypted HTTP| N
    N -->|Decrypted upstream request| A[Application]
```

The web server or reverse proxy that decrypts traffic is the **TLS termination point**. Any onward connection is a separate security channel and needs its own protection if it crosses an untrusted boundary.

## Keys with different jobs

Several cryptographic objects participate:

| Material | Purpose | Lifetime/visibility |
|---|---|---|
| Certificate | Binds an identity to a public key through an issuer's signature | Public; validity-limited |
| Certificate private key | Proves possession of the certified key | Long-lived and secret |
| Ephemeral key-exchange private values | Establish fresh shared secret material | Per connection and secret |
| Symmetric traffic keys | Encrypt and authenticate TLS records | Derived per connection and secret |

Public-key cryptography is useful for signatures and authenticated key establishment. Symmetric cryptography is much faster for bulk data. TLS combines them rather than encrypting every web page directly with the certificate public key.

## PKI and certificate chains

A public-key infrastructure connects a website certificate to a trust decision already present in the client:

```mermaid
flowchart TD
    R[Root CA certificate<br/>trusted by client policy] -->|signs| I[Intermediate CA certificate]
    I -->|signs| L[Leaf certificate<br/>service.example]
    L --> K[Server proves possession<br/>of matching private key]
```

A root certificate is a trust anchor because the browser or operating system trust store accepts it, not merely because it is self-signed. Root private keys are kept highly protected; intermediate CAs perform routine issuance and limit the impact of operational key exposure.

A server typically sends its leaf certificate and required intermediates. The client builds a path to a locally trusted root and checks signatures, validity periods, constraints, key usages, and identity. The root itself normally need not be sent.

Revocation mechanisms include certificate revocation lists and OCSP, but client behavior varies. Short certificate lifetimes reduce exposure and make reliable renewal essential.

## Hostname validation

The client validates the identity it requested against the certificate's Subject Alternative Name entries. A certificate for `service.example` does not automatically cover the server's numeric IP address, a different domain, or every subdomain.

Wildcard identities have limited matching rules and do not mean arbitrary domain ownership. The URL hostname remains important even when a client already knows the destination IP: it drives certificate identity checking and commonly Server Name Indication.

A self-signed certificate can encrypt traffic, but an ordinary public client lacks a trusted chain for its identity. Private environments can install a private CA root into managed trust stores. Disabling verification removes server authentication and permits active interception.

## ECDHE: deriving a shared secret

Modern TLS commonly uses ephemeral elliptic-curve Diffie–Hellman key exchange. Conceptually:

1. The client creates a temporary private value and corresponding public key share.
2. The server independently creates its temporary pair.
3. They exchange public shares.
4. Each combines its private value with the peer's public share.
5. Both derive the same shared secret without transmitting that secret.

A passive observer has the public shares but lacks the private contributions. Key derivation combines the shared secret with the handshake transcript and labels to produce distinct handshake and application traffic secrets.

Unauthenticated Diffie–Hellman alone is vulnerable to an active intermediary that substitutes shares. The server's certificate signature binds the ephemeral exchange to the authenticated server identity.

Ephemeral keys provide **forward secrecy**: if temporary private values are erased correctly, later theft of the certificate private key does not by itself decrypt previously recorded sessions.

## TLS 1.3 handshake lifecycle

```mermaid
sequenceDiagram
    participant C as Client
    participant S as HTTPS server
    C->>S: ClientHello: versions, algorithms, SNI, ALPN, key share
    S->>C: ServerHello: selections and key share
    Note over C,S: Derive handshake traffic keys
    S->>C: EncryptedExtensions and Certificate
    S->>C: CertificateVerify signature and Finished
    Note over C: Validate chain, hostname, signature, transcript
    C->>S: Finished
    Note over C,S: Derive application traffic keys
    C->>S: Encrypted HTTP request
    S->>C: Encrypted HTTP response
```

The **ClientHello** advertises supported versions, cipher suites, groups, and extensions. SNI names the intended virtual server. ALPN offers application protocols such as HTTP/2 and HTTP/1.1. The server selects compatible values and returns its key share.

After ServerHello, TLS 1.3 can encrypt most remaining handshake messages. `CertificateVerify` proves possession of the certificate private key by signing the handshake context. `Finished` authenticates the transcript using derived secret material. The client sends its Finished only after verifying the server side.

Session resumption uses previously issued tickets to establish later connections with less work. TLS 1.3 early data can reduce latency but has replay risks and is unsuitable for operations that cannot tolerate replay unless the application adds protection.

## SNI and ALPN

One IP address can host several HTTPS names. The client sends SNI in the ClientHello so the server can choose the appropriate virtual host and certificate before encrypted HTTP reveals the `Host` field.

ALPN negotiates the application protocol carried inside TLS. It prevents both peers from assuming incompatible protocols after a successful handshake. Traditional SNI is visible to network observers; Encrypted ClientHello can protect more of the ClientHello when supported and correctly deployed.

## Certificate issuance and renewal

Certificate authorities must validate control of an identifier before issuing a publicly trusted certificate. ACME automates account creation, challenges, certificate requests, and renewal.

- **HTTP-01:** the CA retrieves a token-bound response over public port 80.
- **DNS-01:** the CA checks a specific DNS TXT record; this supports wildcard certificates.
- **TLS-ALPN-01:** validation occurs through a special TLS exchange on port 443.

Validation proves control according to the challenge, not organizational virtue. After issuance, the certificate chain and private key must be installed where TLS terminates. Renewal automation must obtain a replacement, install it, and cause the serving process to load it before expiration.

Private-key permissions, backups, rotation, and incident response remain operator responsibilities. Certificate files are public; key files are secrets.

## HTTP redirects and HSTS

HTTP and HTTPS are separate connections. An HTTP response can direct a client to make a new HTTPS request:

```http
HTTP/1.1 308 Permanent Redirect
Location: https://service.example/resource
```

The original HTTP request was still unencrypted. Redirect status also affects method semantics: 301 and 302 are historically allowed to become GET in common clients; 303 directs retrieval with GET; 307 and 308 preserve method and body. API clients should begin with the canonical HTTPS URL rather than depend on redirects for credential-bearing requests.

HTTP Strict Transport Security tells supporting browsers to use HTTPS for future requests to a host for a specified time. It is learned through a valid HTTPS response; preload lists can cover the first visit. HSTS makes certificate failures strict—it does not supply or repair certificates.

## What remains visible

TLS protects HTTP paths, headers, cookies, bodies, and responses after the secure channel is established. Network observers can still generally see endpoint IP addresses, ports, timing, connection sizes, and traffic patterns. Traditional DNS queries can expose names, and unencrypted ClientHello fields may reveal the requested hostname.

The TLS termination point sees plaintext because it must process or forward the HTTP request. HTTPS protects data in transit between TLS peers; it does not automatically protect logs, databases, process memory, client devices, or downstream links.

## Transport identity versus application authorization

Certificate validation answers: “Am I communicating with a server authorized for this hostname?” Application authentication answers: “Who is this user or machine?” Authorization answers: “May that identity perform this operation?”

An HTTP 401 or 403 returned over verified HTTPS shows that TLS succeeded. A 401 generally requests valid application authentication; a 403 means the server understood the identity/request but refuses the operation under its policy. Exact application semantics can vary.

Mutual TLS optionally asks clients to present certificates, but even then the application must map the authenticated certificate identity to permissions.

## Common misconceptions

- **“The certificate encrypts all traffic.”** It authenticates key material; derived symmetric keys protect records.
- **“The public key must stay secret.”** It is intentionally public; the private key must remain secret.
- **“DNS proves server identity.”** DNS locates an address; certificate validation authenticates the requested TLS identity.
- **“A padlock means the application is safe.”** It means the connection passed browser TLS checks.
- **“Redirecting HTTP makes the first request secure.”** That request occurred before the redirect.
- **“HTTPS hides the destination IP.”** Routing still requires visible network-layer destinations.

## Failure model

| Symptom | Likely layer |
|---|---|
| TCP timeout/refusal | Routing, firewall, listener |
| Protocol-version or handshake alert | TLS compatibility or policy |
| Unknown issuer | Missing/incorrect chain or trust anchor |
| Hostname mismatch | URL identity absent from certificate SAN |
| Expired/not-yet-valid | Certificate lifecycle or system clock |
| Redirect loop | Proxy/application scheme awareness and redirect policy |
| HTTP 401/403 | Application identity, token, or authorization |
| HTTP 502 | TLS terminator cannot use its upstream successfully |

## Connection to GitLab Runner

A runner communicates with GitLab's API over HTTPS. TLS authenticates GitLab and protects tokens in transit. GitLab then uses those tokens for application-level identity and authorization. The next guide separates those token lifecycles.

## Review questions

1. Why are symmetric traffic keys used after public-key authentication?<br>
   **Answer:** Symmetric authenticated encryption is efficient for bulk data.
2. What prevents an active attacker from substituting Diffie–Hellman shares?<br>
   **Answer:** The authenticated handshake signature and transcript verification.
3. Why can a valid certificate still lead to HTTP 401?<br>
   **Answer:** TLS server authentication is separate from application authentication.
4. What role does SNI play?<br>
   **Answer:** It tells a multi-host TLS endpoint which server identity/configuration the client intends.
5. Why is renewal more than obtaining a new certificate?<br>
   **Answer:** The serving endpoint must install and load the renewed chain and key.

## References

- [TLS 1.3 specification, RFC 8446](https://www.rfc-editor.org/rfc/rfc8446)
- [HTTP semantics, RFC 9110](https://www.rfc-editor.org/rfc/rfc9110)
- [HTTP/2, RFC 9113](https://www.rfc-editor.org/rfc/rfc9113)
- [HTTP/3, RFC 9114](https://www.rfc-editor.org/rfc/rfc9114)
- [Service identity in TLS, RFC 9525](https://www.rfc-editor.org/rfc/rfc9525)
- [ACME, RFC 8555](https://www.rfc-editor.org/rfc/rfc8555)
- [Let's Encrypt: How it works](https://letsencrypt.org/how-it-works/)
- [HSTS, RFC 6797](https://www.rfc-editor.org/rfc/rfc6797)
