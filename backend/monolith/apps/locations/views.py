from __future__ import annotations

from django.db.models import Q
from django.shortcuts import get_object_or_404
from rest_framework import status
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.permissions import AccountNotLeavingToWrite
from apps.core.pagination import paginated_array_response

from .models import Location
from .permissions import IsLocationCreatorOrReadOnly
from .serializers import PrivateLocationSerializer, serialize_location_for_user


def _locations_queryset():
    return Location.objects.select_related("airport", "created_by", "owner")


def _address_book(user):
    """The member's own points and the shared airports: an address book, not an
    enumerable place directory. Someone else's point is shown, coarse, only
    inside the journey or request it belongs to."""

    return _locations_queryset().filter(
        Q(owner=user)
        | Q(
            owner__isnull=True,
            kind=Location.Kind.AIRPORT,
            coordinates_trusted=True,
        )
    )


class LocationListCreateView(APIView):
    permission_classes = (IsAuthenticated, AccountNotLeavingToWrite)

    def get(self, request: Request) -> Response:
        locations = _address_book(request.user).order_by("-created_at", "-pk")
        return paginated_array_response(
            request,
            locations,
            serialize=lambda rows: [
                serialize_location_for_user(location, request.user)
                for location in rows
            ],
        )

    def post(self, request: Request) -> Response:
        serializer = PrivateLocationSerializer(
            data=request.data,
            context={"request": request},
        )
        serializer.is_valid(raise_exception=True)
        location = serializer.save(created_by=request.user, owner=request.user)
        return Response(
            PrivateLocationSerializer(location).data,
            status=status.HTTP_201_CREATED,
        )


class LocationDetailView(APIView):
    permission_classes = (IsAuthenticated, IsLocationCreatorOrReadOnly)

    def get(self, request: Request, pk: int) -> Response:
        location = get_object_or_404(_address_book(request.user), pk=pk)
        self.check_object_permissions(request, location)
        return Response(serialize_location_for_user(location, request.user))
