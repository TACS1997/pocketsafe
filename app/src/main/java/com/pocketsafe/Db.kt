package com.pocketsafe

import android.content.Context
import androidx.room.Dao
import androidx.room.Database
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.Update
import kotlinx.coroutines.flow.Flow

@Entity data class Account(@PrimaryKey(autoGenerate = true) val id: Long = 0, val name: String, val currency: String = "EUR", val startCents: Long = 0)

/** [key]: a built-in category ("groceries", …) whose name comes from strings.xml; null = made by the user ([name]). */
@Entity data class Category(
    @PrimaryKey(autoGenerate = true) val id: Long = 0, val key: String? = null, val name: String = "",
    val parentId: Long? = null, val icon: String = "category", val color: Long = 0xFF607D8B, val income: Boolean = false,
)

/** [date]: epoch day of the purchase. [source]: manual / import / notif. [importKey] stops a statement row coming in twice. */
@Entity data class Txn(
    @PrimaryKey(autoGenerate = true) val id: Long = 0, val accountId: Long, val cents: Long, val currency: String = "EUR",
    val date: Long, val title: String, val note: String = "", val categoryId: Long? = null,
    val planned: Boolean = false, val excluded: Boolean = false, val source: String = "manual", val importKey: String? = null,
)

/** "This shop is always that category": filled whenever you pick a category for a shop. [name] is norm(merchant). */
@Entity data class Merchant(@PrimaryKey val name: String, val categoryId: Long)

/** A payment read from a notification, waiting for Add / Ignore. [state]: new / added / ignored / unknown (not understood). */
@Entity data class Caught(
    @PrimaryKey(autoGenerate = true) val id: Long = 0, val pkg: String, val text: String, val cents: Long,
    val merchant: String, val time: Long, val state: String = "new",
)

/** A bank's taught CSV/Excel columns (Mapping.json()). */
@Entity data class BankMapping(@PrimaryKey val bank: String, val json: String)

@Dao interface Dao_ {
    @Query("SELECT * FROM Account ORDER BY id") fun accounts(): Flow<List<Account>>
    @Query("SELECT * FROM Account ORDER BY id") suspend fun accountList(): List<Account>
    @Insert suspend fun add(a: Account): Long
    @Update suspend fun update(a: Account)
    @Query("DELETE FROM Account WHERE id = :id") suspend fun deleteAccount(id: Long)
    @Query("DELETE FROM Txn WHERE accountId = :id") suspend fun deleteAccountTxns(id: Long)

    @Query("SELECT * FROM Category ORDER BY income, parentId IS NOT NULL, id") fun categories(): Flow<List<Category>>
    @Query("SELECT * FROM Category") suspend fun categoryList(): List<Category>
    @Insert suspend fun add(c: Category): Long
    @Update suspend fun update(c: Category)
    @Query("DELETE FROM Category WHERE id = :id") suspend fun deleteCategory(id: Long)
    /** Before deleting a category: its transactions and subcategories lose it (not deleted). */
    @Query("UPDATE Txn SET categoryId = NULL WHERE categoryId = :id") suspend fun clearCategoryTxns(id: Long)
    @Query("UPDATE Category SET parentId = NULL WHERE parentId = :id") suspend fun clearCategoryChildren(id: Long)
    @Query("DELETE FROM Merchant WHERE categoryId = :id") suspend fun clearCategoryMerchants(id: Long)
    suspend fun clearCategory(id: Long) { clearCategoryTxns(id); clearCategoryChildren(id); clearCategoryMerchants(id) }

    @Query("SELECT * FROM Txn ORDER BY date DESC, id DESC") fun txns(): Flow<List<Txn>>
    @Query("SELECT * FROM Txn WHERE accountId = :account AND date BETWEEN :from AND :to") suspend fun txnsBetween(account: Long, from: Long, to: Long): List<Txn>
    @Query("SELECT * FROM Txn WHERE id = :id") suspend fun txn(id: Long): Txn?
    @Query("SELECT COUNT(*) FROM Txn WHERE accountId = :account") suspend fun txnCount(account: Long): Int
    @Insert suspend fun add(t: Txn): Long
    @Insert suspend fun addAll(t: List<Txn>)
    @Update suspend fun update(t: Txn)
    @Query("DELETE FROM Txn WHERE id IN (:ids)") suspend fun deleteTxns(ids: List<Long>)
    @Query("SELECT COALESCE(SUM(cents), 0) FROM Txn WHERE accountId = :account AND planned = 0") fun sum(account: Long): Flow<Long>

    @Query("SELECT * FROM Merchant") suspend fun merchants(): List<Merchant>
    @Insert(onConflict = OnConflictStrategy.REPLACE) suspend fun remember(m: Merchant)

    @Query("SELECT * FROM Caught WHERE state = 'new' ORDER BY time DESC") fun caught(): Flow<List<Caught>>
    @Query("SELECT * FROM Caught WHERE id = :id") suspend fun caughtOne(id: Long): Caught?
    @Insert suspend fun add(c: Caught): Long
    @Query("UPDATE Caught SET state = :state WHERE id = :id") suspend fun setCaught(id: Long, state: String)
    @Query("SELECT * FROM Caught WHERE state = 'unknown' ORDER BY time DESC LIMIT 50") suspend fun unknown(): List<Caught>
    @Query("SELECT COUNT(*) FROM Caught WHERE cents = :cents AND merchant = :merchant AND time > :since AND state != 'unknown'") suspend fun recentSame(cents: Long, merchant: String, since: Long): Int

    @Query("SELECT * FROM BankMapping WHERE bank = :bank") suspend fun mapping(bank: String): BankMapping?
    @Query("SELECT * FROM BankMapping") suspend fun mappings(): List<BankMapping>
    @Insert(onConflict = OnConflictStrategy.REPLACE) suspend fun save(m: BankMapping)
}

@Database(entities = [Account::class, Category::class, Txn::class, Merchant::class, Caught::class, BankMapping::class], version = 1)
abstract class AppDb : RoomDatabase() {
    abstract fun dao(): Dao_
    companion object {
        @Volatile private var db: AppDb? = null
        fun get(ctx: Context): AppDb = db ?: synchronized(this) {
            db ?: Room.databaseBuilder(ctx.applicationContext, AppDb::class.java, "pocketsafe.db").build().also { db = it }
        }
        fun dao(ctx: Context) = get(ctx).dao()
    }
}
