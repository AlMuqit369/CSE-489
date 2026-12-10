import 'package:flutter/material.dart';

import 'maintenance.dart';

enum VehicleType {
  sedan('sedan', 'Sedan', Icons.directions_car_filled_outlined),
  suv('suv', 'SUV', Icons.airport_shuttle_outlined),
  hatchback('hatchback', 'Hatchback', Icons.directions_car_outlined),
  motorcycle('motorcycle', 'Motorcycle', Icons.two_wheeler_outlined),
  pickup('pickup', 'Pickup', Icons.local_shipping_outlined),
  van('van', 'Van', Icons.airport_shuttle),
  truck('truck', 'Truck', Icons.fire_truck_outlined),
  other('other', 'Other', Icons.commute_outlined);

  const VehicleType(this.apiValue, this.label, this.icon);

  final String apiValue;
  final String label;
  final IconData icon;

  static VehicleType fromApi(String? value) =>
      VehicleType.values.firstWhere((t) => t.apiValue == value, orElse: () => VehicleType.other);
}

class Vehicle {
  const Vehicle({
    required this.id,
    required this.registrationNumber,
    required this.make,
    required this.model,
    required this.type,
    this.modelYear,
    this.mileageKm,
    this.lastServiceDate,
    this.nextReminder,
    this.dueReminders = 0,
  });

  final int id;
  final String registrationNumber;
  final String make;
  final String model;
  final VehicleType type;
  final int? modelYear;
  final int? mileageKm;

  /// Date of the newest service history entry.
  final DateTime? lastServiceDate;

  /// The most urgent active reminder.
  final Reminder? nextReminder;

  /// How many reminders are overdue or due soon.
  final int dueReminders;

  String get displayName => '$make $model';

  /// e.g. "2019 · Sedan"
  String get subtitle => [if (modelYear != null) '$modelYear', type.label].join(' · ');

  factory Vehicle.fromJson(Map<String, dynamic> json) => Vehicle(
        id: (json['id'] as num).toInt(),
        registrationNumber: json['registration_number'] as String? ?? '',
        make: json['make'] as String? ?? '',
        model: json['model'] as String? ?? '',
        type: VehicleType.fromApi(json['vehicle_type'] as String?),
        modelYear: (json['model_year'] as num?)?.toInt(),
        mileageKm: (json['mileage_km'] as num?)?.toInt(),
        lastServiceDate: parseDay(json['last_service_date']),
        nextReminder: json['next_reminder'] == null
            ? null
            : Reminder.fromJson(json['next_reminder'] as Map<String, dynamic>),
        dueReminders: (json['due_reminders'] as num?)?.toInt() ?? 0,
      );
}

/// Data sent when adding or editing a vehicle.
class VehicleInput {
  const VehicleInput({
    required this.registrationNumber,
    required this.make,
    required this.model,
    required this.type,
    this.modelYear,
    this.mileageKm,
  });

  final String registrationNumber;
  final String make;
  final String model;
  final VehicleType type;
  final int? modelYear;
  final int? mileageKm;

  Map<String, dynamic> toJson() => {
        'registration_number': registrationNumber.trim(),
        'make': make.trim(),
        'model': model.trim(),
        'vehicle_type': type.apiValue,
        'model_year': modelYear,
        'mileage_km': mileageKm,
      };
}
