Public Class Estados
    Public Const cActivo As String = "A"
End Class

Public Enum Prioridad
    Normal
    Urgente = 2
End Enum

Public Class Consultas
    Public Function Usuario(ByVal oConsulta As Object, ByVal sUsuario As String, ByVal sNombre As String) As String
        Dim sql As String = "SELECT * FROM Usuarios WHERE Codigo = @codigo" & vbCrLf
        sql &= " AND Estado IN ('A'" & vbCrLf
        sql &= ")" & vbCrLf
        sql &= " AND Estado = '" & Estados.cActivo & "'" & vbCrLf
        sql &= " AND Prioridad = " & CInt(Prioridad.Urgente) & vbCrLf
        sql &= " AND Grupo = " & oConsulta.Param(sUsuario) & vbCrLf
        sql &= " AND Nombre = " & Escapar(sNombre) & vbCrLf
        'sql &= " WHERE Codigo = '" & sUsuario & "'"
        Return sql
    End Function

    ' Escapa las comillas: el valor no puede cerrar el literal
    Public Function Escapar(ByVal s As String) As String
        Return "'" & s.Replace("'", "''") & "'"
    End Function

    Public Function Filtro(ByVal dt As System.Data.DataTable, ByVal sCodigo As String) As System.Data.DataRow()
        Return dt.Select("Codigo = '" & sCodigo.Replace("'", "''") & "'")
    End Function

    Public Function Script(ByVal sId As String) As String
        Return "document.getElementById('" & sId & "').focus();"
    End Function
End Class