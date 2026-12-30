import 'models.dart';

const String modelChannelNative = 'native';
const String modelChannelTokens = 'tokens';

class ModelSpec {
  const ModelSpec({
    required this.id,
    this.name,
    this.efforts = const <String>[],
    this.input = const <String>[],
    this.vendor,
    this.contextWindow,
    this.maxOutputTokens,
  });

  factory ModelSpec.fromJson(Map<String, dynamic> json) {
    return ModelSpec(
      id: stringValue(json['id']) ?? '',
      name: stringValue(json['name']),
      efforts: asJsonList(
        json['efforts'],
      ).map(stringValue).whereType<String>().toList(growable: false),
      input: asJsonList(
        json['input'],
      ).map(stringValue).whereType<String>().toList(growable: false),
      vendor: stringValue(json['vendor']),
      contextWindow: json['contextWindow'] == null
          ? null
          : intValue(json['contextWindow']),
      maxOutputTokens: json['maxOutputTokens'] == null
          ? null
          : intValue(json['maxOutputTokens']),
    );
  }

  final String id;
  final String? name;
  final List<String> efforts;
  final List<String> input;
  final String? vendor;
  final int? contextWindow;
  final int? maxOutputTokens;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      if (name != null) 'name': name,
      if (efforts.isNotEmpty) 'efforts': efforts,
      if (input.isNotEmpty) 'input': input,
      if (vendor != null) 'vendor': vendor,
      if (contextWindow != null) 'contextWindow': contextWindow,
      if (maxOutputTokens != null) 'maxOutputTokens': maxOutputTokens,
    };
  }
}

class ModelPreferences {
  const ModelPreferences({
    this.disabled = const <String>[],
    this.names = const <String, String>{},
  });

  factory ModelPreferences.fromJson(Map<String, dynamic> json) {
    return ModelPreferences(
      disabled: asJsonList(
        json['disabled'],
      ).map(stringValue).whereType<String>().toList(growable: false),
      names: asJsonMap(
        json['names'],
      ).map((key, value) => MapEntry(key, stringValue(value) ?? '')),
    );
  }

  final List<String> disabled;
  final Map<String, String> names;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'disabled': disabled,
    'names': names,
  };
}

class ModelOffer {
  const ModelOffer({
    required this.format,
    required this.baseUrl,
    this.models = const <ModelSpec>[],
  });

  factory ModelOffer.fromJson(Map<String, dynamic> json) {
    return ModelOffer(
      format: stringValue(json['format']) ?? '',
      baseUrl: stringValue(json['baseUrl']) ?? '',
      models: asJsonList(json['models'])
          .map(asJsonMap)
          .map(ModelSpec.fromJson)
          .where((item) => item.id.isNotEmpty)
          .toList(growable: false),
    );
  }

  final String format;
  final String baseUrl;
  final List<ModelSpec> models;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'format': format,
    'baseUrl': baseUrl,
    'models': models.map((item) => item.toJson()).toList(growable: false),
  };
}

class ModelProfile {
  const ModelProfile({
    required this.id,
    required this.source,
    required this.name,
    required this.originHost,
    required this.offers,
    required this.keyHint,
    required this.strategyName,
    required this.state,
    required this.etag,
    required this.updatedAt,
    required this.preferences,
  });

  factory ModelProfile.fromJson(Map<String, dynamic> json) {
    return ModelProfile(
      id: stringValue(json['id']) ?? '',
      source: stringValue(json['source']) ?? 'manual',
      name: stringValue(json['name']) ?? stringValue(json['id']) ?? '',
      originHost: stringValue(json['originHost']) ?? '',
      offers: asJsonList(json['offers'])
          .map(asJsonMap)
          .map(ModelOffer.fromJson)
          .where((item) => item.format.isNotEmpty)
          .toList(growable: false),
      keyHint: stringValue(json['keyHint']),
      strategyName: stringValue(json['strategyName']),
      state: stringValue(json['state']) ?? 'active',
      etag: stringValue(json['etag']),
      updatedAt: stringValue(json['updatedAt']),
      preferences: ModelPreferences.fromJson(asJsonMap(json['preferences'])),
    );
  }

  final String id;
  final String source;
  final String name;
  final String originHost;
  final List<ModelOffer> offers;
  final String? keyHint;
  final String? strategyName;
  final String state;
  final String? etag;
  final String? updatedAt;
  final ModelPreferences preferences;

  bool get isActive => state == 'active';
  bool get isTokens => source == 'tokens';

  int get modelCount => offers
      .expand((offer) => offer.models)
      .map((model) => model.id)
      .toSet()
      .length;
}

class ModelTarget {
  const ModelTarget({required this.connectorId, required this.runtimeId});

  factory ModelTarget.fromJson(Map<String, dynamic> json) {
    return ModelTarget(
      connectorId: stringValue(json['connectorId']) ?? '',
      runtimeId: stringValue(json['runtimeId']) ?? '',
    );
  }

  final String connectorId;
  final String runtimeId;

  String get key => '$connectorId/$runtimeId';
}

class ModelAssignment {
  const ModelAssignment({
    required this.connectorId,
    required this.runtimeId,
    required this.profileId,
    required this.offerFormat,
    required this.createdRuntime,
    required this.status,
    required this.appliedAt,
  });

  factory ModelAssignment.fromJson(Map<String, dynamic> json) {
    return ModelAssignment(
      connectorId: stringValue(json['connectorId']) ?? '',
      runtimeId: stringValue(json['runtimeId']) ?? '',
      profileId: stringValue(json['profileId']) ?? '',
      offerFormat: stringValue(json['offerFormat']),
      createdRuntime: boolValue(json['createdRuntime']),
      status: stringValue(json['status']) ?? 'applied',
      appliedAt: stringValue(json['appliedAt']),
    );
  }

  final String connectorId;
  final String runtimeId;
  final String profileId;
  final String? offerFormat;
  final bool createdRuntime;
  final String status;
  final String? appliedAt;

  String get id => '$connectorId/$runtimeId';
}

class TokensLinkAccount {
  const TokensLinkAccount({required this.id, this.displayName, this.email});

  factory TokensLinkAccount.fromJson(Map<String, dynamic> json) {
    return TokensLinkAccount(
      id: stringValue(json['id']) ?? '',
      displayName: stringValue(json['displayName']),
      email: stringValue(json['email']),
    );
  }

  final String id;
  final String? displayName;
  final String? email;

  String get label {
    final name = displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final address = email?.trim();
    if (address != null && address.isNotEmpty) return address;
    return id;
  }
}

class TokensLink {
  const TokensLink({
    required this.status,
    this.issuer,
    required this.account,
    this.linkedAt,
    this.relinkSoon = false,
  });

  factory TokensLink.fromJson(Map<String, dynamic> json) {
    return TokensLink(
      status: stringValue(json['status']) ?? '',
      issuer: stringValue(json['issuer']),
      account: TokensLinkAccount.fromJson(asJsonMap(json['account'])),
      linkedAt: stringValue(json['linkedAt']),
      relinkSoon: boolValue(json['relinkSoon']),
    );
  }

  final String status;
  final String? issuer;
  final TokensLinkAccount account;
  final String? linkedAt;
  final bool relinkSoon;

  bool get isLinked => status == 'linked';
}

class TokensLinkStatus {
  const TokensLinkStatus({
    required this.available,
    this.tokensUrl,
    required this.secretConfigured,
    this.link,
  });

  factory TokensLinkStatus.fromJson(Map<String, dynamic> json) {
    final linkJson = asJsonMap(json['link']);
    return TokensLinkStatus(
      available: boolValue(json['available']),
      tokensUrl: stringValue(json['tokensUrl']),
      secretConfigured: boolValue(json['secretConfigured']),
      link: linkJson.isEmpty ? null : TokensLink.fromJson(linkJson),
    );
  }

  final bool available;
  final String? tokensUrl;
  final bool secretConfigured;
  final TokensLink? link;
}

class ChannelSwitch {
  const ChannelSwitch({
    required this.revision,
    required this.state,
    this.startedAt,
    this.finishedAt,
  });

  factory ChannelSwitch.fromJson(Map<String, dynamic> json) {
    return ChannelSwitch(
      revision: intValue(json['revision']),
      state: stringValue(json['state']) ?? '',
      startedAt: stringValue(json['startedAt']),
      finishedAt: stringValue(json['finishedAt']),
    );
  }

  final int revision;
  final String state;
  final String? startedAt;
  final String? finishedAt;
}

class ChannelRuntime {
  const ChannelRuntime({
    required this.connectorId,
    required this.runtimeId,
    this.override,
    required this.desired,
    required this.actual,
    required this.state,
    this.step,
    this.reason,
    this.message,
    this.updatedAt,
    this.desiredGeneration,
    this.appliedGeneration,
    this.observedAt,
    this.retryAt,
  });

  factory ChannelRuntime.fromJson(Map<String, dynamic> json) {
    return ChannelRuntime(
      connectorId: stringValue(json['connectorId']) ?? '',
      runtimeId: stringValue(json['runtimeId']) ?? '',
      override: stringValue(json['override']),
      desired: stringValue(json['desired']) ?? modelChannelNative,
      actual: stringValue(json['actual']) ?? modelChannelNative,
      state: stringValue(json['state']) ?? 'unsupported',
      step: stringValue(json['step']),
      reason: stringValue(json['reason']),
      message: stringValue(json['message']),
      updatedAt: stringValue(json['updatedAt']),
      desiredGeneration: json['desiredGeneration'] == null
          ? null
          : intValue(json['desiredGeneration']),
      appliedGeneration: json['appliedGeneration'] == null
          ? null
          : intValue(json['appliedGeneration']),
      observedAt: stringValue(json['observedAt']),
      retryAt: stringValue(json['retryAt']),
    );
  }

  final String connectorId;
  final String runtimeId;
  final String? override;
  final String desired;
  final String actual;
  final String state;
  final String? step;
  final String? reason;
  final String? message;
  final String? updatedAt;
  final int? desiredGeneration;
  final int? appliedGeneration;
  final String? observedAt;
  final String? retryAt;

  String get id => '$connectorId/$runtimeId';
  ModelTarget get target =>
      ModelTarget(connectorId: connectorId, runtimeId: runtimeId);
  bool get canRetry => state == 'restored' || state == 'failed';
}

class ModelChannelState {
  const ModelChannelState({
    required this.channel,
    required this.revision,
    this.progress,
    this.runtimes = const <ChannelRuntime>[],
  });

  factory ModelChannelState.fromJson(Map<String, dynamic> json) {
    final progress = asJsonMap(json['switch']);
    return ModelChannelState(
      channel: stringValue(json['channel']) ?? modelChannelNative,
      revision: intValue(json['revision']),
      progress: progress.isEmpty ? null : ChannelSwitch.fromJson(progress),
      runtimes: asJsonList(json['runtimes'])
          .map(asJsonMap)
          .map(ChannelRuntime.fromJson)
          .where((item) => item.connectorId.isNotEmpty)
          .toList(growable: false),
    );
  }

  final String channel;
  final int revision;
  final ChannelSwitch? progress;
  final List<ChannelRuntime> runtimes;

  bool uses(String channel) {
    return this.channel == channel ||
        runtimes.any(
          (entry) =>
              entry.override == channel ||
              entry.desired == channel ||
              entry.actual == channel,
        );
  }

  List<ChannelRuntime> rowsFor(String channel) {
    return runtimes
        .where((entry) => entry.desired == channel)
        .toList(growable: false);
  }
}

class ModelConfigOverview {
  const ModelConfigOverview({
    required this.secretConfigured,
    required this.profiles,
    required this.assignments,
    this.channel,
    this.tokens,
  });

  factory ModelConfigOverview.fromJson(Map<String, dynamic> json) {
    final channelJson = asJsonMap(json['channel']);
    final tokensJson = asJsonMap(json['tokens']);
    return ModelConfigOverview(
      secretConfigured: boolValue(json['secretConfigured']),
      profiles: asJsonList(json['profiles'])
          .map(asJsonMap)
          .map(ModelProfile.fromJson)
          .where((item) => item.id.isNotEmpty)
          .toList(growable: false),
      assignments: asJsonList(json['assignments'])
          .map(asJsonMap)
          .map(ModelAssignment.fromJson)
          .where((item) => item.runtimeId.isNotEmpty)
          .toList(growable: false),
      channel: channelJson.isEmpty
          ? null
          : ModelChannelState.fromJson(channelJson),
      tokens: tokensJson.isEmpty ? null : TokensLinkStatus.fromJson(tokensJson),
    );
  }

  final bool secretConfigured;
  final List<ModelProfile> profiles;
  final List<ModelAssignment> assignments;
  final ModelChannelState? channel;
  final TokensLinkStatus? tokens;

  ModelProfile? profileById(String id) {
    for (final profile in profiles) {
      if (profile.id == id) return profile;
    }
    return null;
  }

  int usageOf(String profileId) {
    return assignments
        .where((assignment) => assignment.profileId == profileId)
        .length;
  }

  ModelProfile? get activeTokensProfile {
    for (final profile in profiles) {
      if (profile.isTokens && profile.isActive) return profile;
    }
    return null;
  }
}

class TokensBalance {
  const TokensBalance({this.balance, this.available, this.held, this.bonus});

  factory TokensBalance.fromJson(Map<String, dynamic> json) {
    return TokensBalance(
      balance: stringValue(json['balance']),
      available: stringValue(json['available']),
      held: stringValue(json['held']),
      bonus: stringValue(json['bonus']),
    );
  }

  final String? balance;
  final String? available;
  final String? held;
  final String? bonus;
}

class TokensConsoleLinks {
  const TokensConsoleLinks({
    required this.console,
    required this.billing,
    required this.usage,
  });

  factory TokensConsoleLinks.fromJson(Map<String, dynamic> json) {
    return TokensConsoleLinks(
      console: stringValue(json['console']) ?? '',
      billing: stringValue(json['billing']) ?? '',
      usage: stringValue(json['usage']) ?? '',
    );
  }

  final String console;
  final String billing;
  final String usage;
}

class TokensAccountInfo {
  const TokensAccountInfo({
    required this.account,
    required this.balance,
    required this.links,
  });

  factory TokensAccountInfo.fromJson(Map<String, dynamic> json) {
    return TokensAccountInfo(
      account: TokensLinkAccount.fromJson(asJsonMap(json['account'])),
      balance: TokensBalance.fromJson(asJsonMap(json['balance'])),
      links: TokensConsoleLinks.fromJson(asJsonMap(json['links'])),
    );
  }

  final TokensLinkAccount account;
  final TokensBalance balance;
  final TokensConsoleLinks links;
}

class TokensUsageItem {
  const TokensUsageItem({
    required this.date,
    this.model,
    required this.requests,
    required this.inputTokens,
    required this.outputTokens,
    required this.cacheReadTokens,
    required this.cacheWrite5mTokens,
    required this.cacheWrite1hTokens,
    required this.amountCharged,
  });

  factory TokensUsageItem.fromJson(Map<String, dynamic> json) {
    return TokensUsageItem(
      date: stringValue(json['date']) ?? '',
      model: stringValue(json['model']),
      requests: intValue(json['requests']),
      inputTokens: intValue(json['inputTokens']),
      outputTokens: intValue(json['outputTokens']),
      cacheReadTokens: intValue(json['cacheReadTokens']),
      cacheWrite5mTokens: intValue(json['cacheWrite5mTokens']),
      cacheWrite1hTokens: intValue(json['cacheWrite1hTokens']),
      amountCharged: stringValue(json['amountCharged']) ?? '0',
    );
  }

  final String date;
  final String? model;
  final int requests;
  final int inputTokens;
  final int outputTokens;
  final int cacheReadTokens;
  final int cacheWrite5mTokens;
  final int cacheWrite1hTokens;
  final String amountCharged;

  int get tokens =>
      inputTokens +
      outputTokens +
      cacheReadTokens +
      cacheWrite5mTokens +
      cacheWrite1hTokens;
}

class TokensUsage {
  const TokensUsage({
    required this.from,
    required this.to,
    required this.items,
  });

  factory TokensUsage.fromJson(Map<String, dynamic> json) {
    return TokensUsage(
      from: stringValue(json['from']) ?? '',
      to: stringValue(json['to']) ?? '',
      items: asJsonList(json['items'])
          .map(asJsonMap)
          .map(TokensUsageItem.fromJson)
          .where((item) => item.date.isNotEmpty)
          .toList(growable: false),
    );
  }

  final String from;
  final String to;
  final List<TokensUsageItem> items;
}
