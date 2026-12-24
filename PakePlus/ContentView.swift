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

    // Same colour as the Claude dark page background, so the bands above
    // the status bar and behind the home indicator blend into the page.
    private let pageBackground = Color(red: 25.0 / 255.0, green: 25.0 / 255.0, blue: 25.0 / 255.0)

    var body: some View {
        GeometryReader { geo in
            let safeTop = max(geo.safeAreaInsets.top, windowSafeAreaInsets.top)
            let safeBottom = max(geo.safeAreaInsets.bottom, windowSafeAreaInsets.bottom)
            let topInset = max(8, safeTop - 16)
            let bottomInset = max(8, safeBottom - 16)

            ZStack {
                pageBackground

                // Inset the WebView from the physical edges by the safe area
                // minus 16pt so the page's own layout stays intact: its fixed
                // header and composer stay put and only messages scroll.
                WebView(
                    webUrl: URL(string: webUrl)!,
                    debug: debug,
                    onLoadFinished: {
                        isWebLoaded = true
                    }
                )
                .padding(.top, topInset)
                .padding(.bottom, bottomInset)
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
