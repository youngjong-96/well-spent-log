import 'package:flutter/material.dart';

enum CategoryGroup {
  cafe(Icons.local_cafe_outlined, ['카페', '커피', '간식', '디저트']),
  food(Icons.restaurant_outlined, ['식비', '식사', '밥', '외식']),
  bus(Icons.directions_bus_outlined, ['교통', '버스', '지하철', '택시']),
  life(Icons.shopping_basket_outlined, ['생활', '마트', '생필품']),
  shop(Icons.shopping_bag_outlined, ['쇼핑', '의류', '옷']),
  home(Icons.home_outlined, ['주거', '집', '관리비', '월세', '통신', '휴대폰']),
  subscription(Icons.subscriptions_outlined, ['구독', '고정비', 'OTT']),
  pet(Icons.pets_outlined, ['반려', '펫']),
  health(Icons.medical_services_outlined, ['건강', '의료', '병원', '약']),
  culture(Icons.movie_outlined, ['문화', '여가', '영화', '취미']),
  gift(Icons.card_giftcard_outlined, ['경조사', '선물']),
  education(Icons.school_outlined, ['교육', '학습', '책']),
  travel(Icons.flight_outlined, ['여행', '숙박']),
  car(Icons.directions_car_outlined, ['차량', '주유', '자동차', '차']),
  other(Icons.account_balance_wallet_outlined, ['기타']);

  const CategoryGroup(this.icon, this.keywords);
  final IconData icon;
  final List<String> keywords;

  static CategoryGroup? match(String? name) {
    final text = name?.trim().toUpperCase() ?? '';
    if (text.isEmpty) return other;
    for (final group in values) {
      if (group.keywords.any(text.contains)) return group;
    }
    return null;
  }
}

IconData categoryIconFor(String? name) =>
    (CategoryGroup.match(name) ?? CategoryGroup.other).icon;
