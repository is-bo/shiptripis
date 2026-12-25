from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ("finance", "0050_pickup_difference"),
    ]

    operations = [
        migrations.CreateModel(
            name="ExchangeRate",
            fields=[
                (
                    "currency",
                    models.CharField(max_length=3, primary_key=True, serialize=False),
                ),
                ("pay_rate_micros", models.PositiveBigIntegerField()),
                ("earn_rate_micros", models.PositiveBigIntegerField()),
                ("quoted_at", models.DateTimeField()),
            ],
            options={
                "db_table": "finance_exchange_rate",
            },
        ),
        migrations.AddField(
            model_name="paymentattempt",
            name="charged_currency",
            field=models.CharField(blank=True, db_default="", default="", max_length=3),
        ),
        migrations.AddField(
            model_name="paymentattempt",
            name="charged_minor",
            field=models.PositiveBigIntegerField(blank=True, null=True),
        ),
        migrations.AddField(
            model_name="paymentrefund",
            name="charged_currency",
            field=models.CharField(blank=True, db_default="", default="", max_length=3),
        ),
        migrations.AddField(
            model_name="paymentrefund",
            name="charged_minor",
            field=models.PositiveBigIntegerField(blank=True, null=True),
        ),
    ]
