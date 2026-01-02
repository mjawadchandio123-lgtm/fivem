-- Migration: create vehicle_listings and test_drive_sessions

CREATE TABLE IF NOT EXISTS vehicle_listings (
    id INT AUTO_INCREMENT PRIMARY KEY,
    vehicle_id VARCHAR(64) NOT NULL,
    seller_id VARCHAR(128) NOT NULL,
    price BIGINT NOT NULL,
    listing_fee INT DEFAULT 0,
    description TEXT,
    slot_id INT DEFAULT NULL,
    status ENUM('listed','sold','cancelled') NOT NULL DEFAULT 'listed',
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    INDEX (vehicle_id),
    INDEX (seller_id),
    INDEX (status)
);

CREATE TABLE IF NOT EXISTS test_drive_sessions (
    id INT AUTO_INCREMENT PRIMARY KEY,
    listing_id INT NOT NULL,
    buyer_id VARCHAR(128) NOT NULL,
    start_ts TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    end_ts TIMESTAMP NULL,
    allowed_until TIMESTAMP NULL,
    fee INT DEFAULT 0,
    seller_share INT DEFAULT 0,
    FOREIGN KEY (listing_id) REFERENCES vehicle_listings(id) ON DELETE CASCADE
);
