-- Staging model: cleans the raw customer purchase history (BAN6430 Module 2)

with source as (
    -- keep the original file order so duplicates can be resolved later
    select *, row_number() over () as src_row
    from {{ ref('module2_customer_purchases_raw') }}
),

cleaned as (
    select
        -- 1. Customer ID: remove spaces, force upper case
        upper(trim(custID)) as cust_id,

        -- 2. Name: trim, collapse double spaces, Title Case
        array_to_string(
            list_transform(
                string_split(regexp_replace(lower(trim(custName)), '\s+', ' ', 'g'), ' '),
                lambda w: upper(w[1]) || w[2:]),
            ' ') as cust_name,

        -- 3. Age: 'thirty' -> 30, then keep only realistic ages (18-100)
        case
            when lower(trim(Age)) = 'thirty' then 30
            when try_cast(Age as int) between 18 and 100 then try_cast(Age as int)
            else null
        end as age,

        -- 4. Product: remove spaces + lower case, then map to one spelling
        case regexp_replace(lower(Product), '\s', '', 'g')
            when 'laptop'         then 'Laptop'
            when 'headphones'     then 'Headphones'
            when 'keyboard'       then 'Keyboard'
            when 'mouse'          then 'Mouse'
            when 'monitor'        then 'Monitor'
            when 'webcam'         then 'Webcam'
            when 'dockingstation' then 'Docking Station'
        end as product,

        -- 5. Date: try each of the 4 formats; impossible dates (2021-13-40) -> NULL
        coalesce(
            try_strptime(trim(DatePurchased), '%Y-%m-%d'),
            try_strptime(trim(DatePurchased), '%d/%m/%Y'),
            try_strptime(trim(DatePurchased), '%Y/%m/%d'),
            try_strptime(trim(DatePurchased), '%B %d, %Y')
        )::date as date_purchased,

        -- 6. Price: strip $ and commas, convert to number; zero/negative/text -> NULL
        case
            when try_cast(regexp_replace(trim(Price), '[$,]', '', 'g') as decimal(10,2)) > 0
            then try_cast(regexp_replace(trim(Price), '[$,]', '', 'g') as decimal(10,2))
        end as price,

        -- 7. Rating: keep only whole numbers 1-5
        case
            when try_cast(RatingOfProduct as int) between 1 and 5
            then try_cast(RatingOfProduct as int)
        end as rating,

        -- 8. Advertising channel: merge spelling variants; blank -> 'Unknown'
        case
            when lower(trim(AdvertisingAgency)) in ('google', 'google ads') then 'Google'
            when lower(trim(AdvertisingAgency)) in ('facebook', 'fb')       then 'Facebook'
            when lower(trim(AdvertisingAgency)) = 'linkedin'                then 'LinkedIn'
            when lower(trim(AdvertisingAgency)) = 'email'                   then 'Email'
            when lower(trim(AdvertisingAgency)) = 'referral'                then 'Referral'
            else 'Unknown'
        end as advertising_channel,

        src_row
    from source
)

-- 9. Duplicates: one row per customer; keep the LATEST entry
--    (C007's second row has corrected formatting, so it is treated as the corrected record)
select * exclude (src_row)
from cleaned
qualify row_number() over (partition by cust_id order by src_row desc) = 1
order by cust_id
