import 'package:flutter/material.dart';

import 'package:desk_agent/features/common/signals.dart';

/// The icon and the colour of a kind of shop, by PA's id (Z13): the same in
/// Zakupy and on the map of Miejsca. A kind not named here is a plain shop.
({IconData icon, Color color}) storeLook(BuildContext context, String id) {
  final (icon, kind) = switch (id) {
    'grocery' => (Icons.storefront_outlined, 'ongoing'),
    'diy' => (Icons.handyman_outlined, 'idea'),
    'electrical' => (Icons.electrical_services_outlined, 'idea'),
    'pharmacy' => (Icons.local_pharmacy_outlined, 'deadline'),
    'drugstore' => (Icons.soap_outlined, 'errand'),
    'sports' => (Icons.sports_basketball_outlined, 'errand'),
    'fuel' => (Icons.local_gas_station_outlined, 'deadline'),
    'clothing' => (Icons.checkroom_outlined, 'errand'),
    'pets' => (Icons.pets_outlined, 'idea'),
    'garden' => (Icons.yard_outlined, 'ongoing'),
    'online' => (Icons.language, 'errand'),
    'other' || '' => (Icons.shopping_basket_outlined, ''),
    _ => (Icons.storefront_outlined, 'errand'),
  };
  return (icon: icon, color: kindColor(context, kind));
}
