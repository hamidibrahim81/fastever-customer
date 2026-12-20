import UIKit
import Flutter
import GoogleMaps
import firebase_messaging

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {

    // MARK: - Application Startup

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {

        // Initialize Google Maps
        GMSServices.provideAPIKey("AIzaSyB01Cnq_GNgcPXFHFPTWFmK-sS5WahXDNE")

        // Configure Firebase Messaging for UIScene lifecycle
        FLTFirebaseMessagingPlugin.configureNotificationCenterDelegate()

        // Preserve Flutter application lifecycle
        return super.application(
            application,
            didFinishLaunchingWithOptions: launchOptions
        )
    }

    // MARK: - Flutter Implicit Engine Initialization

    func didInitializeImplicitFlutterEngine(
        _ engineBridge: FlutterImplicitEngineBridge
    ) {

        // Register all Flutter plugins using the UIScene-compatible engine
        GeneratedPluginRegistrant.register(
            with: engineBridge.pluginRegistry
        )
    }
}