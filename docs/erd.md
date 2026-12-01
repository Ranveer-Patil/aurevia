# Corrected entity–relationship model

This is the readable conceptual model. The complete implemented foreign-key model, including composite same-hotel references and all column names, is generated in [schema-relationships.mmd](schema-relationships.mmd). The [data dictionary](data-dictionary.md) contains the exact keys and constraints.

A line represents stored history, not availability at one moment. For example, one room has many allocations over time, while an exclusion constraint prevents their active periods overlapping.

## Billing and booking identity

```mermaid
erDiagram
    HOTEL ||--o{ FOLIO : owns
    CUSTOMER ||--o{ FOLIO : billed_to
    FOLIO ||--o{ BOOKING : consolidates
    FOLIO ||--o{ CHARGE : collects
    BOOKING ||--o{ CHARGE : originates
    FOLIO ||--o{ PAYMENT : receives
    PAYMENT ||--o{ REFUND : returns
    FOLIO ||--o| INVOICE : finalizes
    CHARGE ||--o| CHARGE : reversed_by
```

A booking has exactly one stay/event subtype; this XOR belongs to **booking subtypes**, not to the bill. Thus a folio can legitimately combine stays and events. A reversal is optional and references exactly one original charge; each original permits at most one exact reversal.

## Stays and room history

```mermaid
erDiagram
    BOOKING ||--o| RESERVATION : stay_subtype
    RESERVATION ||--|{ ROOM_ALLOCATION : allocates
    HOTEL ||--o{ ROOM_TYPE : defines
    ROOM_TYPE ||--o{ ROOM : categorizes
    ROOM ||--o{ ROOM_ALLOCATION : calendar
    RESERVATION ||--o{ RESERVATION_GUEST : registers
    GUEST ||--o{ RESERVATION_GUEST : stays
    RESERVATION ||--o{ ROOM_UPGRADE : changes
    ROOM_ALLOCATION ||--o| ROOM_UPGRADE : old_allocation
    ROOM_ALLOCATION ||--o{ ROOM_UPGRADE : new_allocation
```

Stay allocations have a booking; maintenance allocations intentionally do not. The logical reservation link is enforced through the booking foreign key plus allocation trigger. A stay has at least one allocation at creation; released rows remain as history. A booked stay's room periods must stay within its parent dates. The API creates one new allocation per upgrade, although the new-allocation foreign key alone is not unique.

## Events and catering

```mermaid
erDiagram
    BOOKING ||--o| EVENT_RESERVATION : event_subtype
    HOTEL ||--o{ EVENT_SPACE : owns
    EVENT_SPACE ||--o{ EVENT_ALLOCATION : calendar
    EVENT_RESERVATION ||--|| EVENT_ALLOCATION : schedules
    EVENT_RESERVATION ||--o{ EVENT_CATERING : selects
    CATERING_PACKAGE ||--o{ EVENT_CATERING : offers
```

Maintenance event allocations have no booking. Each actual event booking has exactly one event allocation. Multiple events may use the same space at different times. Multiple catering selections, including repeat packages at different serving times, are supported.

## Packages and service usage

```mermaid
erDiagram
    RESERVATION ||--o| PACKAGE_BOOKING : buys
    ACCOMMODATION_PACKAGE ||--o{ PACKAGE_BOOKING : sold_as
    ACCOMMODATION_PACKAGE ||--o{ PACKAGE_SERVICE : includes
    SERVICE ||--o{ PACKAGE_SERVICE : catalog_component
    PACKAGE_BOOKING ||--o{ PACKAGE_ENTITLEMENT : snapshots
    SERVICE ||--o{ PACKAGE_ENTITLEMENT : allowance_for
    BOOKING ||--o{ SERVICE_USAGE : consumes
    SERVICE ||--o{ SERVICE_USAGE : used
```

`PACKAGE_SERVICE` describes current offers. `PACKAGE_ENTITLEMENT` describes what was sold. `SERVICE_USAGE` records repeated consumption, including the quantity covered by the sold allowance. They represent three different facts and should not be collapsed into one guest–service bridge.

## Products and stock

```mermaid
erDiagram
    HOTEL ||--o{ INVENTORY : stocks
    PRODUCT ||--o{ INVENTORY : offered_at
    BOOKING ||--o{ PRODUCT_ORDER : purchases
    PRODUCT_ORDER ||--|{ ORDER_ITEM : contains
    INVENTORY ||--o{ ORDER_ITEM : supplies
    INVENTORY ||--o{ STOCK_MOVEMENT : reconciles
    ORDER_ITEM |o--o{ STOCK_MOVEMENT : sale_or_return
```

`INVENTORY` uses `(hotel_id, product_id)` as its primary key. Every successful order has at least one item, enforced by the transaction routine. Order items use a surrogate id and a unique `(order_id, product_id)` pair. Weak-entity notation is not required simply because an item depends on an order.

## Staff and authorization

```mermaid
erDiagram
    DEPARTMENT ||--o{ STAFF : groups
    STAFF ||--o| APP_USER : may_authenticate
    STAFF ||--o{ STAFF_HOTEL_ROLE : assigned
    HOTEL ||--o{ STAFF_HOTEL_ROLE : permits
    STAFF ||--o{ AUDIT_LOG : acts
    HOTEL ||--o{ AUDIT_LOG : scopes
```

Admin is a role, not a person subtype. Staff may have several hotel-role assignments. `APP_USER` prepares for backend authentication, but no functional credentials or authentication server are delivered in this milestone. `REQUEST_LOG` stores operation retry identity and is separate from the staff action audit.
