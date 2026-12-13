from django.core.management.base import BaseCommand
from pricing.models import VehiclePricing
from website_cms.models import SiteSetting


INITIAL_RATES = [
    {
        'vehicle_code': 'sedan',
        'display_name': 'Sedan (Dzire / Etios)',
        'oneway_rate_per_km': 15.00,
        'roundtrip_rate_per_km': 12.00,
        'min_oneway_km': 130,
        'min_roundtrip_km': 250,
        'driver_allowance_per_day': 400.00,
        'over_400km_driver_allowance': 600.00,
    },
    {
        'vehicle_code': 'muv',
        'display_name': 'MUV / SUV (Ertiga)',
        'oneway_rate_per_km': 19.00,
        'roundtrip_rate_per_km': 16.00,
        'min_oneway_km': 130,
        'min_roundtrip_km': 250,
        'driver_allowance_per_day': 400.00,
        'over_400km_driver_allowance': 600.00,
    },
    {
        'vehicle_code': 'innova',
        'display_name': 'Innova 6+1',
        'oneway_rate_per_km': 20.00,
        'roundtrip_rate_per_km': 18.00,
        'min_oneway_km': 130,
        'min_roundtrip_km': 250,
        'driver_allowance_per_day': 500.00,
        'over_400km_driver_allowance': 600.00,
    },
    {
        'vehicle_code': 'crysta',
        'display_name': 'Innova Crysta Luxury',
        'oneway_rate_per_km': 23.00,
        'roundtrip_rate_per_km': 21.00,
        'min_oneway_km': 130,
        'min_roundtrip_km': 250,
        'driver_allowance_per_day': 500.00,
        'over_400km_driver_allowance': 600.00,
    },
]


class Command(BaseCommand):
    help = 'Explicitly seed initial VehiclePricing and SiteSetting rows into an empty PostgreSQL database.'

    def handle(self, *args, **options):
        for r in INITIAL_RATES:
            VehiclePricing.objects.get_or_create(vehicle_code=r['vehicle_code'], defaults=r)
        SiteSetting.objects.get_or_create(pk=1)
        self.stdout.write(self.style.SUCCESS('Verified/seeded VehiclePricing and SiteSetting records.'))
