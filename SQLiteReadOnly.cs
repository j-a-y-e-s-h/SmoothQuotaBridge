using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class QuotaSqlite {
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)]
    static extern int sqlite3_open_v2(byte[] path, out IntPtr db, int flags, IntPtr vfs);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)]
    static extern int sqlite3_close(IntPtr db);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)]
    static extern int sqlite3_busy_timeout(IntPtr db, int ms);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)]
    static extern int sqlite3_prepare_v2(IntPtr db, byte[] sql, int bytes, out IntPtr stmt, IntPtr tail);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)]
    static extern int sqlite3_step(IntPtr stmt);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)]
    static extern int sqlite3_finalize(IntPtr stmt);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)]
    static extern IntPtr sqlite3_column_text(IntPtr stmt, int col);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)]
    static extern int sqlite3_column_bytes(IntPtr stmt, int col);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)]
    static extern long sqlite3_column_int64(IntPtr stmt, int col);
    static byte[] U(string s) { return Encoding.UTF8.GetBytes(s + "\0"); }
    static string T(IntPtr s,int c) {
        int n=sqlite3_column_bytes(s,c); IntPtr p=sqlite3_column_text(s,c);
        if(p==IntPtr.Zero || n==0) return "";
        byte[] b=new byte[n]; Marshal.Copy(p,b,0,n); return Encoding.UTF8.GetString(b);
    }
    public sealed class Row { public string Key; public string Snapshot; public long UpdatedAt; }
    public sealed class AgRow { public string Id; public string Provider; public string Email; public string Snapshot; public string Status; }
    public static AgRow[] ReadAg(string path) {
        IntPtr db=IntPtr.Zero,stmt=IntPtr.Zero;
        try {
            if(sqlite3_open_v2(U(path),out db,1,IntPtr.Zero)!=0) throw new Exception("Read-only SQLite open failed");
            sqlite3_busy_timeout(db,1200);
            string sql="SELECT id,provider,email,CASE WHEN length(quota_json)<=262144 THEN quota_json ELSE NULL END,status FROM accounts";
            if(sqlite3_prepare_v2(db,U(sql),-1,out stmt,IntPtr.Zero)!=0) throw new Exception("Account quota table unavailable");
            var rows=new List<AgRow>(); int rc;
            while((rc=sqlite3_step(stmt))==100) rows.Add(new AgRow {Id=T(stmt,0),Provider=T(stmt,1),Email=T(stmt,2),Snapshot=T(stmt,3),Status=T(stmt,4)});
            if(rc!=101) throw new Exception("Account quota read failed");
            return rows.ToArray();
        } finally { if(stmt!=IntPtr.Zero) sqlite3_finalize(stmt); if(db!=IntPtr.Zero) sqlite3_close(db); }
    }
    public static Row[] Read(string path) {
        IntPtr db=IntPtr.Zero,stmt=IntPtr.Zero;
        try {
            if(sqlite3_open_v2(U(path),out db,1,IntPtr.Zero)!=0) throw new Exception("Read-only SQLite open failed");
            sqlite3_busy_timeout(db, 1200);
            string sql="SELECT agent_kind,snapshot,updated_at FROM account_usage_snapshots WHERE (agent_kind LIKE 'codex:%' OR agent_kind LIKE 'claude-code:%') AND length(snapshot)<=262144";
            if(sqlite3_prepare_v2(db,U(sql),-1,out stmt,IntPtr.Zero)!=0) throw new Exception("Quota table unavailable");
            var rows=new List<Row>(); int rc;
            while((rc=sqlite3_step(stmt))==100) rows.Add(new Row {Key=T(stmt,0),Snapshot=T(stmt,1),UpdatedAt=sqlite3_column_int64(stmt,2)});
            if(rc!=101) throw new Exception("Quota snapshot read failed");
            return rows.ToArray();
        } finally { if(stmt!=IntPtr.Zero) sqlite3_finalize(stmt); if(db!=IntPtr.Zero) sqlite3_close(db); }
    }
}
