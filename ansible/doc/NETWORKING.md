# Networking: How Packets Reach Processes

Previous: [Docker](DOCKER.md) · [Learning path](DEVOPS_FOUNDATIONS.md) · Next: [HTTPS](HTTPS.md)

## Mental model and terminology

Networking is a stack of independent agreements. An application writes data to a **socket**. A transport protocol identifies endpoint ports and provides its delivery semantics. IP supplies addresses and routing across networks. Link technologies move frames across each local hop.

A useful simplified stack is:

```text
Application: HTTP, DNS, SSH, GitLab APIs
Transport:   TCP or UDP, identified by ports
Network:     IPv4 or IPv6 addresses and routing
Link:        Ethernet/Wi-Fi/virtual links and next-hop delivery
```

Encapsulation adds headers as data moves downward; receiving systems remove and interpret them upward. Firewalls can inspect and decide at several points.

## Interfaces, addresses, and routes

A network interface is a kernel attachment point for sending and receiving packets. It may represent physical hardware, loopback, a virtual Ethernet endpoint, a bridge, tunnel, or other device. An interface can have multiple addresses.

An IP address identifies an interface location for routing purposes; it does not identify an application. A routing table selects a next hop and outgoing interface using the most specific matching prefix. A default route handles destinations without a more specific route.

```mermaid
flowchart LR
    P[Process socket] --> K[Host network stack]
    K --> R{Routing table}
    R -->|local route| L[Local interface/socket]
    R -->|connected subnet| N[Neighbor on link]
    R -->|default route| G[Gateway/router]
    G --> I[Other networks]
```

Loopback addresses such as `127.0.0.1` remain on the local network namespace. A service listening only on loopback is intentionally unavailable through an external interface. In a container, loopback belongs to the container's network namespace.

## Private and public addresses

Public IP addresses are globally routable under Internet routing policy. Private IPv4 ranges are intended for internal networks and are not globally routed. A cloud instance may have only a private address on its interface while a cloud gateway maps a public address to it.

Address scope and reachability are different. A public address can be blocked; a private address can be reachable over a VPN or private interconnect. IPv6 commonly gives interfaces globally scoped addresses without IPv4-style address translation, but firewalls still enforce policy.

## NAT and connection tracking

Network Address Translation rewrites packet addresses or ports. Source NAT commonly maps internal client connections to a gateway's external address. Destination NAT or port forwarding maps traffic arriving at one address/port to another endpoint.

Stateful network devices maintain **connection-tracking** entries so reply traffic can be associated with an established flow and translated consistently. For TCP this state follows handshake and teardown events; for UDP it uses time-bounded flow observations despite UDP having no protocol connection.

NAT is address translation, not encryption and not an identity system. It often obscures internal addressing as a side effect, but security policy belongs in explicit filtering rules.

## DNS resolution

DNS maps hierarchical names to typed records. A client typically asks a local stub resolver, which may consult caches, search domains, and configured recursive resolvers. The recursive resolver follows or uses cached referrals through the DNS hierarchy until it can return an answer.

```mermaid
sequenceDiagram
    participant A as Application
    participant S as Stub resolver
    participant R as Recursive resolver
    participant H as DNS hierarchy
    A->>S: Resolve service.example
    S->>R: Query A/AAAA
    alt Cached answer
        R-->>S: Cached records and remaining TTL
    else Cache miss
        R->>H: Follow delegations and query authority
        H-->>R: Authoritative records
        R-->>S: Answer and TTL
    end
    S-->>A: One or more addresses
```

An `A` record maps to IPv4; `AAAA` maps to IPv6; `CNAME` aliases one name to another. TTL controls cache lifetime, so DNS changes propagate gradually. Different clients may temporarily see different answers.

DNS finds candidate destinations. It does not prove that a service is running or that the endpoint is authorized for the name. DNSSEC authenticates DNS data origin and integrity where validated; HTTPS certificate validation is a separate mechanism.

## TCP, UDP, and ports

TCP provides an ordered byte stream with retransmission, flow control, and congestion control. A TCP connection is identified by protocol plus source address/port and destination address/port. Its three-way handshake synchronizes state before application data:

```mermaid
sequenceDiagram
    participant C as Client
    participant S as Server
    C->>S: SYN
    S->>C: SYN + ACK
    C->>S: ACK
    C->>S: Application bytes
```

TCP preserves byte order, not application message boundaries. HTTP must define its own framing.

UDP sends independent datagrams without TCP's connection establishment, ordered delivery, or retransmission guarantees. Applications can add reliability when needed. DNS commonly uses UDP for ordinary queries and TCP when required; QUIC builds secure reliable streams over UDP.

A **port** is a 16-bit transport-layer number used to demultiplex traffic to sockets. TCP port 443 and UDP port 443 are separate namespaces. A process creates a socket, binds it to a local address and port, and listens if using a connection-oriented server pattern.

Listening on `0.0.0.0:443` means all local IPv4 addresses, subject to routing and policy. It does not mean all remote clients can reach it. Listening on `127.0.0.1:443` limits the socket to loopback delivery.

## Packet flow through cloud and host controls

```mermaid
flowchart LR
    C[Client] --> DNS[DNS resolution]
    DNS --> GW[Internet and cloud edge]
    GW --> CF[Cloud firewall/security rules]
    CF --> NAT[Public/private address mapping]
    NAT --> HF[Host firewall]
    HF --> LS[Listening socket]
    LS --> APP[Application]
```

Cloud security lists/groups and host firewalls are independent policy engines. Both must permit the required path. Return traffic also needs a route and compatible policy. Stateful rules can automatically admit replies to established flows; stateless designs require explicit rules in each direction.

Rule order matters in ordered firewall chains. An allow rule placed after an unconditional reject is never reached. A “port open” scanner result is an observation about a particular source, destination, protocol, address family, and time—not a universal property of a machine.

## Docker networking

A Docker bridge is a host virtual Layer-2 domain. A container receives a network namespace and one end of a virtual Ethernet pair; the peer connects to the bridge. Routes lead traffic through the host. Outbound IPv4 traffic is often source-NATed, and published ports use forwarding rules or a proxy path for inbound traffic.

```mermaid
flowchart LR
    EXT[External client] --> HP[Host published port]
    HP --> B[Docker bridge]
    B --> V[veth pair]
    V --> NS[Container network namespace]
    NS --> CP[Container process port]
```

Container-to-container service discovery on a user-defined network uses container/service names. Hardcoding a container IP is fragile because addresses belong to runtime network state. Host networking, macvlan, overlay networks, and Kubernetes networking use different attachment models.

## Security boundaries and trust

Network reachability grants an opportunity to communicate, not permission to use an application. Firewalls constrain flows by attributes such as addresses, ports, protocol, interface, direction, and state. TLS authenticates and protects higher-layer traffic. Application tokens authorize operations. These controls complement rather than replace one another.

Exposing an administrative service to every source enlarges its attack surface even if it requires a password. Prefer narrowly scoped routes and source rules, strong endpoint authentication, patched software, and observable logs.

## Common misconceptions

- **“DNS sends traffic to the server.”** DNS returns records; routing sends packets.
- **“A public IP must appear on the VM interface.”** Clouds can map it at an edge gateway.
- **“Open port means healthy application.”** It only indicates some path reached a listener or responder.
- **“A container's localhost is the host.”** Loopback belongs to the current network namespace.
- **“NAT is a firewall.”** Translation and filtering are separate functions even when one device performs both.
- **“TCP connections are identified by server port alone.”** The address/port pair at both endpoints and protocol distinguish a flow.

## Systematic failure diagnosis

Follow the packet rather than changing several layers at once:

| Observation | What it establishes | Next area |
|---|---|---|
| Name-resolution failure | No usable destination was obtained | Resolver, records, delegation, DNS reachability |
| “Network/address unreachable” | Local or upstream routing rejected the path | Address family, routes, gateway |
| Timeout | No timely response reached the client | Filtering, routing, listener, return path |
| Connection refused | Destination actively reported no acceptable listener | Bind address, port, service state |
| TCP connects, TLS fails | Transport path works | Certificate, protocol, name, time |
| HTTP status returned | Network and HTTP exchange completed | Application routing, authentication, behavior |

Timeouts are ambiguous because silent firewall drops, missing return routes, and an overloaded endpoint can look similar. Evidence from both endpoints and intermediate policy narrows the cause.

## Connection to HTTPS

Once DNS produces an address and TCP reaches port 443, TLS can begin. Networking delivers bytes; it does not authenticate their application-level meaning. The next guide explains how HTTPS establishes a protected channel over that path.

## Review questions

1. Why can a service listen locally but remain unreachable publicly?<br>
   **Answer:** Bind address, routing, cloud rules, or host firewall may exclude the public path.
2. What does a TCP port identify?<br>
   **Answer:** A transport-layer endpoint namespace used with addresses and protocol to select a socket/flow.
3. Why can DNS changes appear inconsistent?<br>
   **Answer:** Recursive and client caches retain records according to TTL and local policy.
4. Is NAT encryption?<br>
   **Answer:** No; it rewrites address or port fields.
5. Why does receiving HTTP 401 rule out a blocked TCP port?<br>
   **Answer:** The server had to receive the request and return an HTTP response.

## References

- [IPv4 specification](https://www.rfc-editor.org/rfc/rfc791)
- [IPv6 specification](https://www.rfc-editor.org/rfc/rfc8200)
- [TCP specification](https://www.rfc-editor.org/rfc/rfc9293)
- [UDP specification](https://www.rfc-editor.org/rfc/rfc768)
- [DNS concepts and facilities](https://www.rfc-editor.org/rfc/rfc1034)
- [DNS implementation and specification](https://www.rfc-editor.org/rfc/rfc1035)
- [Linux network namespaces](https://man7.org/linux/man-pages/man7/network_namespaces.7.html)
- [Docker networking](https://docs.docker.com/engine/network/)
