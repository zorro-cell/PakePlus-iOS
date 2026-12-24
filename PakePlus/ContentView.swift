//
//  ContentView.swift
//  PakePlus
//
//  Created by Song on 2025/3/29.
//

import SwiftUI
import UIKit

struct ContentView: View {
    // read value from info
    let webUrl = Bundle.main.object(forInfoDictionaryKey: "WEBURL") as? String ?? ""
    let debug = Bundle.main.object(forInfoDictionaryKey: "DEBUG") as? Bool ?? false
    let fullScreen = Bundle.main.object(forInfoDictionaryKey: "FULLSCREEN") as? Bool ?? false
    let launchImage = Bundle.main.object(forInfoDictionaryKey: "LAUNCHIMAGE") as? Bool ?? false
    let screenOn = Bundle.main.object(forInfoDictionaryKey: "SCREENON") as? Bool ?? false

    @Environment(\.scenePhase) private var scenePhase
    @State private var isWebLoaded: Bool = false

    // Gemini's dark page background is pure black; use the same colour so the
    // band above the status bar blends into the page.
    private let pageBackground = Color.black

    var body: some View {
        GeometryReader { geo in
            let safeTop = max(geo.safeAreaInsets.top, windowSafeAreaInsets.top)
            let topInset = max(8, safeTop - 16)

            ZStack {
                pageBackground

                // Inset the WebView from the top edge by the safe area minus
                // 16pt so the page's own header sits right under the status
                // bar; the bottom edge is left to the page's own safe-area
                // handling (Gemini positions its composer with
                // env(safe-area-inset-bottom)).
                WebView(
                    webUrl: URL(string: webUrl)!,
                    debug: debug,
                    onLoadFinished: {
                        isWebLoaded = true
                    }
                )
                .padding(.top, topInset)
                .allowsHitTesting(isWebLoaded)

                // loading screen
                if !isWebLoaded && launchImage {
                    Image("LaunchScreen")
                        .resizable()
                        .scaledToFill()
                        .ignoresSafeArea()
                        .transition(.opacity)
                }
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .statusBarHidden(fullScreen)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = screenOn
        }
        .onChange(of: scenePhase) { phase in
            UIApplication.shared.isIdleTimerDisabled = screenOn && (phase == .active)
        }
    }

    private var windowSafeAreaInsets: UIEdgeInsets {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })?.safeAreaInsets ?? .zero
    }
}

// #Preview {
//     ContentView()
// }
