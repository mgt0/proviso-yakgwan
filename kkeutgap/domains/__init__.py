"""분야 등록표. 분야를 더하려면 파일 하나를 만들고 여기에 한 줄을 넣는다."""

from types import ModuleType

from . import purchase, rental, subscription, wedding

DOMAINS: dict[str, ModuleType] = {
    "purchase": purchase,
    "subscription": subscription,
    "wedding": wedding,
    "rental": rental,
}
