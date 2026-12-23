"""Page-number paging for the collections the app reads as a bare JSON array."""

from __future__ import annotations

from django.core.paginator import EmptyPage, Paginator
from rest_framework.exceptions import NotFound, ValidationError
from rest_framework.response import Response


class OnePagePaginator(Paginator):
    """Reads the first page before it counts.

    Most members have one page of anything, and its length is the count. COUNT
    runs only when a longer list is asked how long it is.
    """

    def page(self, number):
        if str(number) != "1":
            return super().page(number)
        rows = list(self.object_list[: self.per_page + 1])
        if len(rows) <= self.per_page:
            self.count = len(rows)
        return self._get_page(rows[: self.per_page], 1, self)


def paginated_array_response(
    request,
    queryset,
    *,
    serialize,
    default_page_size: int = 100,
    max_page_size: int = 100,
) -> Response:
    """Page a queryset as a JSON array; the paging travels in the headers.

    The app reads the array and follows ``X-Next-Page`` (``ApiClient.getListPage``
    and ``getAllPages``).
    """

    params = request.query_params
    for name in ("page", "page_size"):
        if len(params.getlist(name)) > 1:
            raise ValidationError({name: f"{name} must be supplied once."})
    try:
        page_number = int(params.get("page", "1"))
        page_size = int(params.get("page_size", str(default_page_size)))
    except (TypeError, ValueError) as exc:
        raise ValidationError(
            {"detail": "page and page_size must be integers."}
        ) from exc
    if page_number < 1:
        raise ValidationError({"page": "page must be at least 1."})
    if not 1 <= page_size <= max_page_size:
        raise ValidationError(
            {"page_size": f"page_size must be between 1 and {max_page_size}."}
        )

    paginator = OnePagePaginator(queryset, page_size)
    try:
        page = paginator.page(page_number)
    except EmptyPage as exc:
        raise NotFound("Invalid page.") from exc

    response = Response(serialize(page.object_list))
    response["X-Total-Count"] = str(paginator.count)
    response["X-Page"] = str(page.number)
    response["X-Page-Size"] = str(page_size)
    if page.has_next():
        response["X-Next-Page"] = str(page.next_page_number())
    if page.has_previous():
        response["X-Previous-Page"] = str(page.previous_page_number())
    return response
