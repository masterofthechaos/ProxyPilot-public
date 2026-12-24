import Foundation
import Network
import ProxyPilotCore

enum PreflightCheckStatus: String, Codable {
    case pass
    case confirmed
    case info
    case warning
    case fail
}

enum PreflightFixAction: String, Codable {
    case openMasterKeyEditor
    case openUpstreamKeyEditor
    case resetProxyURL
    case resetUpstreamURL
    case usePort4001
    case none
}

struct PreflightCheckResult: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let detail: String
    let status: PreflightCheckStatus
    let fixAction: PreflightFixAction
}

struct PreflightContext: Equatable {
    let proxyURLString: String
    let useBuiltInProxy: Bool
    let requireLocalAuth: Bool
    let upstreamProvider: UpstreamProvider
    let upstreamAPIBaseURLString: String
    let fallbackUpstreamBaseURLString: String
    let hasMasterKey: Bool
    let hasUpstreamKey: Bool
}

struct ProxyURLValidation: Equatable {
    let url: URL
    let host: String
    let port: Int
}

@MainActor
final class PreflightService {
    private let proxyService: ProxyService

    init(proxyService: ProxyService = ProxyService()) {
        self.proxyService = proxyService
    }

    func run(context: PreflightContext) -> [PreflightCheckResult] {
        var results: [PreflightCheckResult] = []

        let proxyValidation = validateProxyURL(context.proxyURLString)
        switch proxyValidation {
        case .success(let valid):
            results.append(.init(
                id: "proxy_url",
                title: String(localized: "Proxy URL"),
                detail: String(localized: "Using") + " " + valid.url.absoluteString,
                status: .pass,
                fixAction: .none
            ))

            if context.useBuiltInProxy {
                if valid.host == "127.0.0.1" || valid.host == "localhost" {
                    results.append(.init(
                        id: "builtin_localhost",
                        title: String(localized: "Built-in Host Restriction"),
                        detail: String(localized: "Built-in mode is safely scoped to localhost."),
                        status: .pass,
                        fixAction: .none
                    ))
                } else {
                    results.append(.init(
                        id: "builtin_localhost",
                        title: String(localized: "Built-in Host Restriction"),
                        detail: String(localized: "Built-in proxy only supports 127.0.0.1 or localhost."),
                        status: .fail,
                        fixAction: .resetProxyURL
                    ))
                }
            }

            if isPortAvailable(valid.port) {
                results.append(.init(
                    id: "port_available",
                    title: String(localized: "Proxy Port Availability"),
                    detail: String(localized: "Port") + " \(valid.port) " + String(localized: "is available."),
                    status: .pass,
                    fixAction: .none
                ))
            } else {
                results.append(.init(
                    id: "port_available",
                    title: String(localized: "Proxy Port Availability"),
                    detail: String(localized: "Port") + " \(valid.port) " + String(localized: "is already in use."),
                    status: .fail,
                    fixAction: .usePort4001
                ))
            }

        case .failure(let issue):
            results.append(.init(
                id: "proxy_url",
                title: String(localized: "Proxy URL"),
                detail: issue.message,
                status: .fail,
                fixAction: .resetProxyURL
            ))
        }

        let upstreamBaseURL = validatedUpstreamBaseURL(context.upstreamAPIBaseURLString)
        if upstreamBaseURL != nil {
            results.append(.init(
                id: "upstream_base",
                title: context.upstreamProvider.isLocal
                    ? String(localized: "Local Provider Base URL")
                    : String(localized: "Upstream API Base URL"),
                detail: context.upstreamProvider.isLocal
                    ? "\(context.upstreamProvider.title) " + String(localized: "base URL is valid.")
                    : String(localized: "Upstream API base URL is valid."),
                status: .pass,
                fixAction: .none
            ))
        } else {
            results.append(.init(
                id: "upstream_base",
                title: String(localized: "Upstream API Base URL"),
                detail: String(localized: "Invalid upstream base URL."),
                status: .fail,
                fixAction: .resetUpstreamURL
            ))
        }

        let automaticBuiltInCredential = context.useBuiltInProxy
            && (context.requireLocalAuth || context.hasUpstreamKey)
        let masterKeyRequired = !context.useBuiltInProxy
        if automaticBuiltInCredential {
            results.append(.init(
                id: "master_key",
                title: String(localized: "Local Proxy Credential"),
                detail: context.hasMasterKey
                    ? String(localized: "Automatic local client credential is stored in Keychain.")
                    : String(localized: "ProxyPilot will create an automatic local client credential when the proxy starts."),
                status: context.hasMasterKey ? .pass : .info,
                fixAction: .none
            ))
        } else if masterKeyRequired {
            if context.hasMasterKey {
                results.append(.init(
                    id: "master_key",
                    title: String(localized: "Local Proxy Password"),
                    detail: String(localized: "Local Proxy Password is set in Keychain."),
                    status: .pass,
                    fixAction: .none
                ))
            } else {
                results.append(.init(
                    id: "master_key",
                    title: String(localized: "Local Proxy Password"),
                    detail: String(localized: "Missing Local Proxy Password in Keychain."),
                    status: .fail,
                    fixAction: .openMasterKeyEditor
                ))
            }
        } else if context.hasMasterKey {
            results.append(.init(
                id: "master_key",
                title: String(localized: "Local Proxy Credential"),
                detail: String(localized: "Automatic local client credential is stored in Keychain and will be used whenever protection is required."),
                status: .pass,
                fixAction: .none
            ))
        } else {
            results.append(.init(
                id: "master_key",
                title: String(localized: "Local Proxy Credential"),
                detail: String(localized: "ProxyPilot will create an automatic local client credential if protection becomes necessary. No action required."),
                status: .info,
                fixAction: .none
            ))
        }

        if !context.upstreamProvider.requiresAPIKey {
            let detail = "\(context.upstreamProvider.title) " + String(localized: "does not require an API key in ProxyPilot.")
            results.append(.init(
                id: "upstream_key",
                title: String(localized: "Provider API Key"),
                detail: detail,
                status: .info,
                fixAction: .none
            ))
        } else if context.hasUpstreamKey {
            results.append(.init(
                id: "upstream_key",
                title: String(localized: "Upstream API Key"),
                detail: String(localized: "Upstream API key is set in Keychain."),
                status: .pass,
                fixAction: .none
            ))
        } else {
            results.append(.init(
                id: "upstream_key",
                title: String(localized: "Upstream API Key"),
                detail: String(localized: "Missing upstream API key in Keychain."),
                status: .fail,
                fixAction: .openUpstreamKeyEditor
            ))
        }

        if context.upstreamProvider == .ollama || context.upstreamProvider == .lmStudio
            || context.upstreamProvider == .rapidMLX || context.upstreamProvider == .nineRouter,
           let upstreamBaseURL {
            let reachable = !isLocalProviderPortAvailable(upstreamBaseURL)
            results.append(.init(
                id: "local_provider_reachability",
                title: "\(context.upstreamProvider.title) " + String(localized: "Server Reachability"),
                detail: reachable
                    ? "\(context.upstreamProvider.title) " + String(localized: "appears to be listening at") + " \(upstreamBaseURL.absoluteString)."
                    : localProviderReachabilityHint(for: context.upstreamProvider, baseURL: upstreamBaseURL),
                status: reachable ? .pass : .warning,
                fixAction: .none
            ))
        }

        return results
    }

    func validatedUpstreamBaseURL(_ raw: String) -> URL? {
        guard let normalized = proxyService.normalizedUpstreamAPIBase(from: raw),
              let components = URLComponents(url: normalized, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = components.host,
              !host.isEmpty else {
            return nil
        }
        return normalized
    }

    func validateProxyURL(_ raw: String) -> Result<ProxyURLValidation, AppIssue> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http",
              let host = components.host,
              !host.isEmpty else {
            return .failure(AppIssue(
                code: .invalidProxyURL,
                title: String(localized: "Invalid Proxy URL"),
                message: String(localized: "Proxy URL must use http format, for example http://127.0.0.1:4000."),
                actions: [.resetProxyURL]
            ))
        }

        let port = components.port ?? 4000
        guard (1...65535).contains(port) else {
            return .failure(AppIssue(
                code: .invalidPortRange,
                title: String(localized: "Invalid Port"),
                message: String(localized: "Proxy port must be between 1 and 65535."),
                actions: [.resetProxyURL]
            ))
        }

        guard let url = components.url else {
            return .failure(AppIssue(
                code: .invalidProxyURL,
                title: String(localized: "Invalid Proxy URL"),
                message: String(localized: "Proxy URL could not be parsed."),
                actions: [.resetProxyURL]
            ))
        }

        return .success(ProxyURLValidation(url: url, host: host.lowercased(), port: port))
    }

    func isPortAvailable(_ port: Int) -> Bool {
        guard let endpointPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            return false
        }

        do {
            let listener = try NWListener(using: .tcp, on: endpointPort)
            listener.cancel()
            return true
        } catch {
            return false
        }
    }

    private func isLocalProviderPortAvailable(_ url: URL) -> Bool {
        guard let port = url.port ?? defaultPort(for: url),
              (1...65535).contains(port) else {
            return false
        }
        return isPortAvailable(port)
    }

    private func defaultPort(for url: URL) -> Int? {
        switch url.scheme?.lowercased() {
        case "http":
            return 80
        case "https":
            return 443
        default:
            return nil
        }
    }

    private func localProviderReachabilityHint(for provider: UpstreamProvider, baseURL: URL) -> String {
        switch provider {
        case .ollama:
            return "Ollama is not listening at \(baseURL.absoluteString). Start it with `ollama serve`, then pull a model such as `ollama pull qwen2.5-coder:0.5b`."
        case .omlx:
            return "oMLX is not listening at \(baseURL.absoluteString). Start oMLX, load a model, and check its configured server URL."
        case .lmStudio:
            return "LM Studio is not listening at \(baseURL.absoluteString). Start LM Studio's local server and load an OpenAI-compatible model."
        case .rapidMLX:
            return "Rapid-MLX is not listening at \(baseURL.absoluteString). Start it with `rapid-mlx serve <model> --port 8000`, for example `rapid-mlx serve qwen3.5-4b-4bit --port 8000`."
        case .nineRouter:
            return "9Router is not listening at \(baseURL.absoluteString). Start 9Router and confirm its dashboard is configured."
        default:
            return "\(provider.title) is not listening at \(baseURL.absoluteString)."
        }
    }
}
