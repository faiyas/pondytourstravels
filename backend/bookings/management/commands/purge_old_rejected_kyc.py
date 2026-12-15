from datetime import timedelta
from django.core.management.base import BaseCommand
from django.utils import timezone
from bookings.models import Driver


class Command(BaseCommand):
    help = 'Purge sensitive KYC images for rejected/abandoned driver applications older than N days.'

    def add_arguments(self, parser):
        parser.add_argument('--days', type=int, default=30, help='Age threshold in days (default: 30)')
        parser.add_argument('--dry-run', action='store_true', help='Print count without modifying records')

    def handle(self, *args, **options):
        days = max(1, int(options['days']))
        cutoff = timezone.now() - timedelta(days=days)
        qs = Driver.objects.filter(
            status__in=['rejected', 'pending'],
            documents_approved=False,
            updated_at__lt=cutoff,
        ).exclude(
            vehicle_front_photo__isnull=True,
            vehicle_interior_photo__isnull=True,
            rc_document__isnull=True,
            insurance_document__isnull=True,
            license_document__isnull=True,
        )
        count = qs.count()
        if options['dry_run']:
            self.stdout.write(f'[DRY RUN] Would purge KYC blobs on {count} unapproved drivers older than {days} days.')
            return

        updated = qs.update(
            vehicle_front_photo=None,
            vehicle_interior_photo=None,
            rc_document=None,
            insurance_document=None,
            license_document=None,
        )
        self.stdout.write(self.style.SUCCESS(f'Purged KYC image payloads on {updated} unapproved/rejected drivers older than {days} days.'))
