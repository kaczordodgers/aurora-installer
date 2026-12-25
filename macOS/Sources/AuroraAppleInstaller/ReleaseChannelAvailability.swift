#if os(macOS)
  import Foundation

  /// What one release channel offers this Mac, as the channel menu shows it.
  ///
  /// Only a verified catalog can say "no release" or "not for this Mac": a
  /// channel whose catalog cannot be fetched or verified is `checkFailed`,
  /// never mistaken for an empty one.
  public enum ReleaseChannelAvailability: Equatable, Sendable {
    /// The verified catalog admits this Mac.
    case available
    /// The verified catalog admits no Mac at all.
    case noRelease
    /// Edge has no published, qualified Alpha yet. No other channel is substituted.
    case notPublished
    /// The verified catalog admits other Macs but not this one.
    case modelUnavailable(supportedDeviceIdentifiers: [String])
    case checkFailed(ReleaseChannelCheckFailure)

    public init(admittedDeviceIdentifiers: [String], deviceIdentifier: String) {
      if admittedDeviceIdentifiers.isEmpty {
        self = .noRelease
      } else if admittedDeviceIdentifiers.contains(deviceIdentifier) {
        self = .available
      } else {
        self = .modelUnavailable(supportedDeviceIdentifiers: admittedDeviceIdentifiers)
      }
    }

    public init(checkError error: any Error) {
      if error as? InstallerReleaseConfigurationError == .edgeAlphaUnavailable {
        self = .notPublished
        return
      }
      self = .checkFailed(ReleaseChannelCheckFailure(error))
    }

    /// Whether choosing this channel can lead anywhere. A channel that could
    /// not be checked stays selectable, so choosing it retries.
    public var isSelectable: Bool {
      switch self {
      case .available, .checkFailed: true
      case .noRelease, .notPublished, .modelUnavailable: false
      }
    }
  }

  public enum ReleaseChannelCheckFailure: Equatable, Sendable {
    /// The catalog could not be downloaded.
    case network
    /// A catalog arrived but failed its signature, format, or rollback check,
    /// or this app's own release configuration could not be read.
    case verification

    public init(_ error: any Error) {
      if error is URLError {
        self = .network
        return
      }
      switch error as? InstallerReleaseConfigurationError {
      case .unexpectedHTTPStatus, .catalogUnreachable, .catalogCertificateDateInvalid:
        self = .network
      default:
        self = .verification
      }
    }
  }

  /// What one profile's Edge catalog says about this Mac when choosing the
  /// default channel. Being listed makes Edge selectable on a Mac; being
  /// family-qualified (the Mac's chip family passed the Edge rows on a named
  /// machine) makes Edge its default.
  public struct EdgeCatalogCheck: Equatable, Sendable {
    public let availability: ReleaseChannelAvailability
    /// The verified catalog admits this Mac and lists it as family-qualified
    /// in `edgeQualification.devices`.
    public let qualifiesThisMac: Bool

    public init(availability: ReleaseChannelAvailability, qualifiesThisMac: Bool = false) {
      self.availability = availability
      self.qualifiesThisMac = availability == .available && qualifiesThisMac
    }
  }

  /// One read of one channel's catalog: what it offers this Mac, and the room
  /// its release needs on macOS.
  public struct ReleaseChannelCheck: Equatable, Sendable {
    public let catalog: EdgeCatalogCheck
    /// What planning withholds from Linux before any of the release is
    /// downloaded. Nil when the catalog has no release for this Mac.
    public let planningReserveBytes: UInt64?

    public init(catalog: EdgeCatalogCheck, planningReserveBytes: UInt64? = nil) {
      self.catalog = catalog
      self.planningReserveBytes = planningReserveBytes
    }

    public init(checkError error: any Error) {
      self.init(
        catalog: EdgeCatalogCheck(availability: ReleaseChannelAvailability(checkError: error)))
    }
  }

  extension InstallerReleaseAssetCoordinator {
    /// Reads one channel's signed catalog once and says what it offers this
    /// Mac, whether this Mac is family-qualified (Edge only) and the room the
    /// release needs. Read-only: it checks the rollback floor but records
    /// nothing.
    public func check(
      configuration: InstallerReleaseConfiguration,
      channel: ReleaseChannel,
      deviceIdentifier: String,
      validationTime: Date,
      previouslyAcceptedCatalog: AcceptedCatalogIdentity?
    ) async -> ReleaseChannelCheck {
      do {
        let catalog = try await verifiedCatalog(
          configuration: configuration,
          channel: channel,
          validationTime: validationTime,
          previouslyAcceptedCatalog: previouslyAcceptedCatalog
        )
        var reserve: UInt64?
        if case .admitted(let record) = catalog.support.admission(for: deviceIdentifier) {
          reserve = record.delivery?.planningReserveBytes(payloadBytesOnDisk: 0)
        }
        return ReleaseChannelCheck(
          catalog: EdgeCatalogCheck(
            availability: ReleaseChannelAvailability(
              admittedDeviceIdentifiers: catalog.support.deviceIdentifiers,
              deviceIdentifier: deviceIdentifier
            ),
            qualifiesThisMac: ReleaseCatalogChannelPolicy.qualifiedDeviceIdentifiers(
              edgePayload: catalog.payload
            ).contains(deviceIdentifier)
          ),
          planningReserveBytes: reserve
        )
      } catch {
        return ReleaseChannelCheck(checkError: error)
      }
    }

    /// `check` for one profile's Edge catalog, without the release's size.
    public func edgeCheck(
      configuration: InstallerReleaseConfiguration,
      deviceIdentifier: String,
      validationTime: Date,
      previouslyAcceptedCatalog: AcceptedCatalogIdentity?
    ) async -> EdgeCatalogCheck {
      await check(
        configuration: configuration, channel: .edge, deviceIdentifier: deviceIdentifier,
        validationTime: validationTime, previouslyAcceptedCatalog: previouslyAcceptedCatalog
      ).catalog
    }

    /// `check`, reduced to what the channel offers this Mac.
    public func availability(
      configuration: InstallerReleaseConfiguration,
      channel: ReleaseChannel,
      deviceIdentifier: String,
      validationTime: Date,
      previouslyAcceptedCatalog: AcceptedCatalogIdentity?
    ) async -> ReleaseChannelAvailability {
      await check(
        configuration: configuration, channel: channel, deviceIdentifier: deviceIdentifier,
        validationTime: validationTime, previouslyAcceptedCatalog: previouslyAcceptedCatalog
      ).catalog.availability
    }
  }
#endif
