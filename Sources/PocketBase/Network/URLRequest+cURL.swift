//
//  URLRequest+cURL.swift
//  PocketBase
//
//  Created by Brianna Zamora on 8/17/24.
//

import Foundation

extension URLRequest {
    /// A one-line description that is safe to write to a log: the method and
    /// the URL, with no headers or body and with query values removed
    /// (`GET https://example.com/api/logs?page&perPage`).
    ///
    /// Headers carry the auth token, bodies carry passwords, and query values
    /// carry file tokens and filters, so none of them belong in a log.
    public var logDescription: String {
        let method = httpMethod ?? "GET"
        guard let url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return method
        }
        if let items = components.queryItems, !items.isEmpty {
            components.queryItems = items.map { URLQueryItem(name: $0.name, value: nil) }
        }
        components.user = nil
        components.password = nil
        return "\(method) \(components.string ?? url.path)"
    }

    /// The request as a `curl` command, **including the `Authorization`
    /// header and the body**. For pasting into a terminal while debugging;
    /// never write it to a log.
    public var cURL: String {
        let newLine: String
        newLine = "\\\n"
        var method: String
        method = "--request "
        method = method + "\(self.httpMethod ?? "GET") \(newLine)"
        let urlArgument = "--url "
        let url: String = urlArgument + "\'\(self.url?.absoluteString ?? "")\' \(newLine)"
        
        var cURL = "curl "
        var header = ""
        var data: String = ""
        
        if let httpHeaders = self.allHTTPHeaderFields, httpHeaders.keys.count > 0 {
            for (key,value) in httpHeaders {
                var headerFlag: String
                headerFlag = "--header "
                header += headerFlag + "\'\(key): \(value)\' \(newLine)"
            }
        }
        
        if
            let bodyData = httpBody,
            let bodyString = String(
                data: bodyData,
                encoding: .utf8
            ),
            !bodyString.isEmpty
        {
            data = "--data '\(bodyString)'"
        }
        
        cURL += method + url + header + data
        
        return cURL
    }
}
