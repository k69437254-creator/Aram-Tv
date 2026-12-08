import 'package:hive/hive.dart';
import '../models/models.dart';

/// تم تجنّب build_runner عمداً (لا يتوفر إنترنت/تنفيذ تلقائي في كل بيئة بناء)
/// عبر كتابة محوّلات Hive يدوياً. كل typeId يجب أن يبقى ثابتاً وفريداً حتى
/// لا تُكسر البيانات المخزَّنة بين التحديثات.

const int kSatelliteTypeId = 0;
const int kTransponderTypeId = 1;
const int kChannelTypeId = 2;
const int kEpgProgramTypeId = 3;
const int kPairedDeviceTypeId = 4;
const int kPolarizationTypeId = 5;
const int kBroadcastStandardTypeId = 6;
const int kChannelCategoryTypeId = 7;
const int kPairedRoleTypeId = 8;

void registerHiveAdapters() {
  Hive
    ..registerAdapter(PolarizationAdapter())
    ..registerAdapter(BroadcastStandardAdapter())
    ..registerAdapter(ChannelCategoryAdapter())
    ..registerAdapter(PairedRoleAdapter())
    ..registerAdapter(SatelliteAdapter())
    ..registerAdapter(TransponderAdapter())
    ..registerAdapter(ChannelAdapter())
    ..registerAdapter(EpgProgramAdapter())
    ..registerAdapter(PairedDeviceAdapter());
}

class PolarizationAdapter extends TypeAdapter<Polarization> {
  @override
  final int typeId = kPolarizationTypeId;

  @override
  Polarization read(BinaryReader reader) =>
      Polarization.values[reader.readByte()];

  @override
  void write(BinaryWriter writer, Polarization obj) =>
      writer.writeByte(obj.index);
}

class BroadcastStandardAdapter extends TypeAdapter<BroadcastStandard> {
  @override
  final int typeId = kBroadcastStandardTypeId;

  @override
  BroadcastStandard read(BinaryReader reader) =>
      BroadcastStandard.values[reader.readByte()];

  @override
  void write(BinaryWriter writer, BroadcastStandard obj) =>
      writer.writeByte(obj.index);
}

class ChannelCategoryAdapter extends TypeAdapter<ChannelCategory> {
  @override
  final int typeId = kChannelCategoryTypeId;

  @override
  ChannelCategory read(BinaryReader reader) =>
      ChannelCategory.values[reader.readByte()];

  @override
  void write(BinaryWriter writer, ChannelCategory obj) =>
      writer.writeByte(obj.index);
}

class PairedRoleAdapter extends TypeAdapter<PairedRole> {
  @override
  final int typeId = kPairedRoleTypeId;

  @override
  PairedRole read(BinaryReader reader) => PairedRole.values[reader.readByte()];

  @override
  void write(BinaryWriter writer, PairedRole obj) =>
      writer.writeByte(obj.index);
}

class SatelliteAdapter extends TypeAdapter<Satellite> {
  @override
  final int typeId = kSatelliteTypeId;

  @override
  Satellite read(BinaryReader reader) {
    final count = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < count; i++) reader.readByte(): reader.read(),
    };
    return Satellite(
      id: fields[0] as String,
      name: fields[1] as String,
      orbitalPosition: fields[2] as double,
      isEnabled: fields[3] as bool? ?? true,
      isBuiltIn: fields[4] as bool? ?? false,
    );
  }

  @override
  void write(BinaryWriter writer, Satellite obj) {
    writer
      ..writeByte(5)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(obj.orbitalPosition)
      ..writeByte(3)
      ..write(obj.isEnabled)
      ..writeByte(4)
      ..write(obj.isBuiltIn);
  }
}

class TransponderAdapter extends TypeAdapter<Transponder> {
  @override
  final int typeId = kTransponderTypeId;

  @override
  Transponder read(BinaryReader reader) {
    final count = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < count; i++) reader.readByte(): reader.read(),
    };
    return Transponder(
      id: fields[0] as String,
      satelliteId: fields[1] as String,
      frequencyMhz: fields[2] as int,
      polarization: fields[3] as Polarization,
      symbolRateKs: fields[4] as int,
      fec: fields[5] as String,
      standard: fields[6] as BroadcastStandard,
      label: fields[7] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, Transponder obj) {
    writer
      ..writeByte(8)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.satelliteId)
      ..writeByte(2)
      ..write(obj.frequencyMhz)
      ..writeByte(3)
      ..write(obj.polarization)
      ..writeByte(4)
      ..write(obj.symbolRateKs)
      ..writeByte(5)
      ..write(obj.fec)
      ..writeByte(6)
      ..write(obj.standard)
      ..writeByte(7)
      ..write(obj.label);
  }
}

class ChannelAdapter extends TypeAdapter<Channel> {
  @override
  final int typeId = kChannelTypeId;

  @override
  Channel read(BinaryReader reader) {
    final count = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < count; i++) reader.readByte(): reader.read(),
    };
    return Channel(
      id: fields[0] as String,
      name: fields[1] as String,
      transponderId: fields[2] as String,
      category: fields[3] as ChannelCategory,
      streamUrl: fields[4] as String,
      logoUrl: fields[5] as String?,
      epgChannelId: fields[6] as String?,
      isFavorite: fields[7] as bool? ?? false,
      parentalPin: fields[8] as String?,
      userAgent: fields[9] as String?,
      sortOrder: fields[10] as int? ?? 0,
    );
  }

  @override
  void write(BinaryWriter writer, Channel obj) {
    writer
      ..writeByte(11)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(obj.transponderId)
      ..writeByte(3)
      ..write(obj.category)
      ..writeByte(4)
      ..write(obj.streamUrl)
      ..writeByte(5)
      ..write(obj.logoUrl)
      ..writeByte(6)
      ..write(obj.epgChannelId)
      ..writeByte(7)
      ..write(obj.isFavorite)
      ..writeByte(8)
      ..write(obj.parentalPin)
      ..writeByte(9)
      ..write(obj.userAgent)
      ..writeByte(10)
      ..write(obj.sortOrder);
  }
}

class EpgProgramAdapter extends TypeAdapter<EpgProgram> {
  @override
  final int typeId = kEpgProgramTypeId;

  @override
  EpgProgram read(BinaryReader reader) {
    final count = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < count; i++) reader.readByte(): reader.read(),
    };
    return EpgProgram(
      id: fields[0] as String,
      channelId: fields[1] as String,
      title: fields[2] as String,
      start: fields[3] as DateTime,
      end: fields[4] as DateTime,
      description: fields[5] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, EpgProgram obj) {
    writer
      ..writeByte(6)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.channelId)
      ..writeByte(2)
      ..write(obj.title)
      ..writeByte(3)
      ..write(obj.start)
      ..writeByte(4)
      ..write(obj.end)
      ..writeByte(5)
      ..write(obj.description);
  }
}

class PairedDeviceAdapter extends TypeAdapter<PairedDevice> {
  @override
  final int typeId = kPairedDeviceTypeId;

  @override
  PairedDevice read(BinaryReader reader) {
    final count = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < count; i++) reader.readByte(): reader.read(),
    };
    return PairedDevice(
      id: fields[0] as String,
      displayName: fields[1] as String,
      role: fields[2] as PairedRole,
      ipAddress: fields[3] as String,
      port: fields[4] as int,
      pairedAt: fields[5] as DateTime,
    );
  }

  @override
  void write(BinaryWriter writer, PairedDevice obj) {
    writer
      ..writeByte(6)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.displayName)
      ..writeByte(2)
      ..write(obj.role)
      ..writeByte(3)
      ..write(obj.ipAddress)
      ..writeByte(4)
      ..write(obj.port)
      ..writeByte(5)
      ..write(obj.pairedAt);
  }
}
